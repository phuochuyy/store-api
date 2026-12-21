require 'swagger_helper'

RSpec.describe 'Statistics API', type: :request do
  extend ContractSchemas

  let(:current_user) { create(:user, :admin) }
  let(:Authorization) { auth_headers(current_user)['Authorization'] }

  path '/api/v1/statistics/dashboard' do
    get 'Store totals (admin)' do
      tags 'Statistics'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'cancelled orders count, but their value is not revenue' do
        before do
          create(:order, total_amount: 30)
          create(:order, :cancelled, total_amount: 100)
        end

        schema envelope({ total_orders: { type: :integer }, total_revenue: { type: :string },
                          total_products: { type: :integer }, total_customers: { type: :integer } })
        run_test! do |response|
          expect(response.parsed_body['data']).to include('total_orders' => 2, 'total_revenue' => '30.0')
        end
      end

      response '403', 'customers cannot read statistics' do
        let(:current_user) { create(:user) }

        schema ref('ErrorResponse')
        run_test!
      end

      response '401', 'no token' do
        let(:Authorization) { nil }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/statistics/inventory' do
    get 'Stock levels (admin)' do
      tags 'Statistics'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      summary_list = { type: :array, items: { type: :object, required: %w[id name stock_quantity] } }

      response '200', 'low stock and out of stock are separate lists' do
        before do
          create(:product, name: 'Few', stock_quantity: 3, price: 10)
          create(:product, name: 'None', stock_quantity: 0)
          create(:product, name: 'Plenty', stock_quantity: 50, price: 2)
        end

        schema envelope({ low_stock_products: summary_list, out_of_stock_products: summary_list,
                          total_inventory_value: { type: :string }, products_by_brand: { type: :object },
                          products_by_category: { type: :object } })
        run_test! do |response|
          data = response.parsed_body['data']
          expect(data['low_stock_products']).to eq([{ 'id' => Product.find_by!(name: 'Few').id, 'name' => 'Few',
                                                      'stock_quantity' => 3 }])
          expect(data['out_of_stock_products'].pluck('name')).to eq(['None'])
          expect(data['total_inventory_value']).to eq('130.0')
        end
      end

      response '403', 'customers cannot read statistics' do
        let(:current_user) { create(:user) }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/statistics/sales' do
    get 'Sales over a period (admin)' do
      tags 'Statistics'
      security [{ bearerAuth: [] }]
      produces 'application/json'
      parameter name: :start_date, in: :query, type: :string, required: false
      parameter name: :end_date, in: :query, type: :string, required: false

      response '200', 'the whole final day, without cancelled amounts' do
        let(:start_date) { '2026-07-03' }
        let(:end_date) { '2026-07-03' }

        before do
          day = Time.zone.local(2026, 7, 3)
          create(:order, total_amount: 30, created_at: day.end_of_day.change(usec: 0))
          create(:order, :cancelled, total_amount: 100, created_at: day)
          create(:order, total_amount: 80, created_at: day.next_day)
        end

        schema envelope({ total_sales: { type: :string }, total_orders: { type: :integer },
                          average_order_value: { type: :string, nullable: true }, sales_by_day: { type: :object },
                          top_customers: { type: :array,
                                           items: { type: :object, required: %w[email name total_sales] } } })
        run_test! do |response|
          expect(response.parsed_body['data']).to include(
            'total_orders' => 2, 'total_sales' => '30.0', 'average_order_value' => '30.0',
            'sales_by_day' => { '2026-07-03' => '30.0' },
            'top_customers' => [{ 'email' => 'customer@example.com', 'name' => 'John Doe', 'total_sales' => '30.0' }]
          )
        end
      end

      response '200', 'the last 30 days when no range is given' do
        schema envelope({ total_sales: { type: :string }, total_orders: { type: :integer } },
                        required: %i[total_sales total_orders])
        run_test!
      end

      [{ start_date: 'invalid', end_date: '2026-07-03' }, { start_date: nil, end_date: '2026-07-03' },
       { start_date: '2026-07-04', end_date: '2026-07-03' }].each do |range|
        response '400', "rejects #{range.compact}" do
          let(:start_date) { range[:start_date] }
          let(:end_date) { range[:end_date] }

          schema ref('ErrorResponse')
          run_test!
        end
      end
    end
  end
end
