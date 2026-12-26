require 'rails_helper'

# The client learns what it can correct, and nothing about the code or the database (KI-058).
RSpec.describe 'Error details', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:body) { response.parsed_body }
  let(:sql_error) { ActiveRecord::StatementInvalid.new('PG::UndefinedColumn: SELECT "secret" FROM "users"') }

  before { allow(Sentry).to receive(:capture_exception) }

  def reported = have_received(:capture_exception)

  it 'keeps the message of an unexpected exception from the client' do
    allow(StockAlert).to receive(:includes).and_raise(sql_error)
    get '/api/v1/stock_alerts', headers: auth_headers(admin)

    expect(response).to have_http_status(:unprocessable_content)
    expect(body['message']).to eq('Failed to retrieve stock alerts')
    expect(response.body).not_to include('SELECT')
    expect(Sentry).to reported.with(sql_error)
  end

  it 'does not tell an anonymous client why the token could not be checked' do
    headers = auth_headers(create(:user))
    lost = ActiveRecord::ConnectionNotEstablished.new('connection to server at "10.0.0.5" failed')
    allow(User).to receive(:find_by).and_raise(lost)
    get '/api/v1/orders', headers: headers

    expect(response).to have_http_status(:unauthorized)
    expect(response.body).not_to include('10.0.0.5')
    expect(Sentry).to reported.with(lost)
  end

  it 'says which field of a record is wrong' do
    alert = StockAlert.create!(product: create(:product), alert_type: 'low_stock', threshold: 10, current_stock: 3,
                               triggered_at: 1.hour.ago)
    patch "/api/v1/stock_alerts/#{alert.id}", params: { stock_alert: { status: 'lost' } }.to_json,
                                              headers: auth_headers(admin)

    expect(response).to have_http_status(:unprocessable_content)
    expect(body['errors']).to eq(['Status is not included in the list'])
    expect(Sentry).not_to reported
  end

  it 'says that a date is wrong' do
    get '/api/v1/stock_alerts', params: { start_date: 'soon', end_date: '2026-01-01' }, headers: auth_headers(admin)

    expect(response).to have_http_status(:unprocessable_content)
    expect(body['message']).to eq('start_date and end_date must be dates (YYYY-MM-DD)')
    expect(Sentry).not_to reported
  end

  it 'says what is missing, without the query' do
    result = Orders::OrderCreationService.create_order(attributes_for(:order).merge(user: create(:user)),
                                                       [{ product_id: 0, quantity: 1 }])

    expect(result).to eq(success: false, error: 'Failed to create order', details: ['Product not found'])
    expect(Sentry).not_to reported
  end
end
