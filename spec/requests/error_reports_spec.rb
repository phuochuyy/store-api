require 'rails_helper'
require 'sentry/test_helper'

# An exception that the app rescues to answer the client must still reach the error tracker.
RSpec.describe 'Error reports', type: :request do
  include Sentry::TestHelper

  before do
    setup_sentry_test
    # Sentry's helper removes this one after each example.
    Sentry::Scope.global_event_processors.replace([ErrorContext.method(:call)])
  end

  after { teardown_sentry_test }

  let(:event) { sentry_events.sole }

  it 'reports the exception behind a 500, with the id of the request' do
    allow(Products::ProductService).to receive(:list_products).and_raise('no mailbox jane@example.com')
    get '/api/v1/products'

    expect(response).to have_http_status(:internal_server_error)
    expect(event.exception.values.first.value).to eq('no mailbox [email] (RuntimeError)')
    expect(event.tags).to include(request_id: response.headers['X-Request-ID'])
  end

  it 'says who was signed in, by id only' do
    user = create(:user)
    allow(Carts::CartService).to receive(:get_or_create_cart).and_raise('boom')
    get '/api/v1/carts', headers: auth_headers(user)

    expect(event.user).to eq(id: user.id)
  end

  it 'reports an exception that a service turns into an answer' do
    order = create(:order)
    allow(order).to receive(:with_lock).and_raise(ActiveRecord::StatementInvalid, 'connection lost')

    expect(Orders::OrderCancellationService.cancel_order(order, create(:user))).to include(success: false)
    expect(event.exception.values.first.type).to eq('ActiveRecord::StatementInvalid')
  end

  it 'does not report what a customer did wrong' do
    product = create(:product, stock_quantity: 1)
    result = Orders::OrderCreationService.create_order(attributes_for(:order).merge(user: create(:user)),
                                                       [{ product_id: product.id, quantity: 5 }])
    get "/api/v1/products/#{product.id + 1}"

    expect(result).to include(success: false, details: /Insufficient stock/)
    expect(sentry_events).to be_empty
  end

  it 'tags the error of a job with the request that started it' do
    stub_const('BrokenJob', Class.new(ApplicationJob) { def perform = raise('boom') })
    Sidekiq::Context.with(request_id: 'abc') { expect { BrokenJob.perform_now }.to raise_error('boom') }

    expect(event.tags).to include(request_id: 'abc')
  end
end
