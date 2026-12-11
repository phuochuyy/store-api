require 'rails_helper'

RSpec.describe 'Sales statistics', type: :request do
  let(:headers) { auth_headers(create(:user, :admin)) }

  it 'counts cancelled orders but excludes their value from dashboard revenue' do
    create(:order, total_amount: 30)
    create(:order, :cancelled, total_amount: 100)
    get '/api/v1/statistics/dashboard', headers: headers
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.fetch('data')).to include('total_orders' => 2, 'total_revenue' => '30.0')
  end

  it 'includes the whole final day and excludes cancelled amounts from all sales breakdowns' do
    day = Time.zone.local(2026, 7, 3)
    create(:order, total_amount: 30, created_at: day.end_of_day.change(usec: 0))
    create(:order, :cancelled, total_amount: 100, created_at: day)
    create(:order, total_amount: 80, created_at: day.next_day)
    get '/api/v1/statistics/sales', params: { start_date: '2026-07-03', end_date: '2026-07-03' }, headers: headers
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.fetch('data')).to include(
      'total_orders' => 2, 'total_sales' => '30.0', 'average_order_value' => '30.0',
      'sales_by_day' => { '2026-07-03' => '30.0' }, 'top_customers' => [[['customer@example.com', 'John Doe'], '30.0']]
    )
  end

  it 'rejects invalid, incomplete or reversed date ranges' do
    [{ start_date: 'invalid', end_date: '2026-07-03' }, { end_date: '2026-07-03' },
     { start_date: '2026-07-04', end_date: '2026-07-03' }].each do |params|
      get '/api/v1/statistics/sales', params: params, headers: headers
      expect(response).to have_http_status(:bad_request)
    end
  end
end
