require 'rails_helper'

RSpec.describe 'Metrics', type: :request do
  def with_env(**values)
    stub_const('ENV', ENV.to_h.merge(values.transform_keys(&:to_s)))
  end

  # The value of a line such as `name{label="value"} 1.0`, or nil.
  def value(name, **labels)
    get '/metrics'
    expect(response).to have_http_status(:ok)
    line = response.body.lines.find do |text|
      text.match?(/\A#{name}[{ ]/) && labels.all? { |label, value| text.include?(%(#{label}="#{value}")) }
    end
    line.split.last.to_f if line
  end

  def change_of(name, **labels)
    before = value(name, **labels).to_f
    yield
    value(name, **labels) - before
  end

  describe 'who may read them' do
    it 'needs the token, when there is one' do
      with_env(METRICS_TOKEN: 'secret')

      get '/metrics'
      expect(response).to have_http_status(:unauthorized)
      get '/metrics', headers: { 'Authorization' => 'Bearer wrong' }
      expect(response).to have_http_status(:unauthorized)
      get '/metrics', headers: { 'Authorization' => 'Bearer secret' }
      expect(response).to have_http_status(:ok)
      expect(response.headers['Content-Type']).to start_with('text/plain; version=0.0.4')
    end

    it 'is nobody in production without a token' do
      allow(Rails.env).to receive(:local?).and_return(false)

      ['', nil].each do |token|
        with_env(METRICS_TOKEN: token)
        get '/metrics', headers: { 'Authorization' => 'Bearer ' }
        expect(response).to have_http_status(:not_found)
      end
    end
  end

  it 'says how long the oldest event has waited to be passed on' do
    expect(value('domain_events_waiting_seconds')).to eq(0)

    DomainEvent.create!(name: 'order_paid', payload: {}, created_at: 10.minutes.ago)
    expect(value('domain_events_waiting_seconds')).to be_within(5).of(600)
  end

  describe 'requests' do
    it 'counts them by action and status, not by path' do
      products = create_list(:product, 2)
      action = 'products/products#show'

      found = change_of('http_request_duration_seconds_count', action: action, status: 200) do
        products.each { |product| get "/api/v1/products/#{product.id}" }
      end
      missing = change_of('http_request_duration_seconds_count', action: action, status: 404) do
        get '/api/v1/products/nothing'
      end

      expect([found, missing]).to eq([2, 1])
      expect(value('http_request_duration_seconds_bucket', action: action, status: 200, le: '+Inf')).to be >= 2
      expect(value('http_request_database_seconds_total', action: action)).to be_positive
    end

    it 'counts an exception as the error the client gets' do
      event = ActiveSupport::Notifications::Event.new('process_action.action_controller', nil, nil, '1',
                                                      controller: 'ApiDocsController', action: 'index',
                                                      exception: ['ActionController::BadRequest', 'bad'])
      allow(event).to receive(:duration).and_return(400)

      added = change_of('http_request_duration_seconds_sum', action: 'api_docs#index', status: 400) do
        Metrics::Requests.record(event)
      end
      expect(added).to be_within(0.001).of(0.4)
    end

    it 'leaves out health checks and itself' do
      ['/api/v1/health', '/health/all', '/health', '/metrics'].each { |path| get path }

      get '/metrics'
      expect(response.body).not_to match(/action="(metrics|health|ok_computer)/)
    end

    it 'counts those a rate limit refused' do
      request = Rack::Attack::Request.new('rack.attack.matched' => 'logins/ip')

      added = change_of('http_requests_throttled_total', limit: 'logins/ip') do
        ActiveSupport::Notifications.instrument('throttle.rack_attack', request: request)
      end
      expect(added).to eq(1)
    end
  end

  describe 'the shop' do
    it 'counts what happens to orders, once it is saved' do
      order = create(:order)

      added = change_of('shop_events_total', event: 'order_shipped') do
        order.events.create!(event: 'order_shipped')
        OrderEvent.transaction(requires_new: true) do
          order.events.create!(event: 'order_shipped')
          raise ActiveRecord::Rollback
        end
      end
      expect(added).to eq(1)
    end

    it 'does not fail an order when Redis is down' do
      order = create(:order)
      allow(Sidekiq).to receive(:redis).and_raise(RedisClient::CannotConnectError)

      expect { order.events.create!(event: 'order_shipped') }.to change(OrderEvent, :count).by(1)
    end
  end

  describe 'the state of the app' do
    it 'has the jobs and the database connections' do
      expect(value('redis_up')).to eq(1)
      expect(value('sidekiq_jobs_processed_total')).to be >= 0
      expect(value('sidekiq_jobs_dead')).to be >= 0
      expect(value('shop_events_total', event: 'refund_failed')).to be >= 0
      expect(value('database_connections_max', role: 'writing')).to be_positive
      expect(value('database_replica_used')).to be_nil
    end

    it 'still answers when Redis is down' do
      allow(Sidekiq).to receive(:redis).and_raise(RedisClient::CannotConnectError)

      expect(value('redis_up')).to eq(0)
      expect(value('database_connections_busy', role: 'writing')).to be >= 0
    end
  end
end
