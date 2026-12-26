require 'rails_helper'

# What the log says about real requests, through every middleware.
RSpec.describe 'Request logs', type: :request do
  let(:output) { StringIO.new }
  let(:json_log) { Logs.json_logger(output) }
  let(:lines) { output.string.lines.map { |line| JSON.parse(line) } }

  before { Rails.logger.broadcast_to(json_log) }
  after { Rails.logger.stop_broadcasting_to(json_log) }

  it 'names the request on every line with the id the client gets' do
    get '/api/v1/products', headers: { 'X-Request-ID' => 'from-the-client' }

    expect(response.headers['X-Request-ID']).to eq('from-the-client')
    expect(lines.pluck('request_id').uniq).to eq(['from-the-client'])
    expect(lines).to include(include('method' => 'GET', 'path' => '/api/v1/products', 'status' => 200))
  end

  it 'finds the exception of a failed request by its id' do
    allow(Products::ProductService).to receive(:list_products).and_raise('the shelf fell')
    get '/api/v1/products'

    failed = lines.select { |line| line['request_id'] == response.headers['X-Request-ID'] }
    expect(failed).to include(include('status' => 500),
                              include('level' => 'error', 'message' => include('the shelf fell')))
  end

  it 'never holds the email of a person who signs up or in' do
    post '/api/v1/auth/login', params: { email: 'jane@example.com', password: 'wrong' }, as: :json
    user = create(:user, email: 'john@example.com', password: 'Password123!',
                         password_confirmation: 'Password123!')
    post '/api/v1/auth/login', params: { email: user.email, password: 'Password123!' }, as: :json

    expect(response).to have_http_status(:ok)
    expect(output.string).to include("Successful login for user: #{user.id}")
    expect(output.string).not_to match(/jane|john|\[email\]/)
  end
end
