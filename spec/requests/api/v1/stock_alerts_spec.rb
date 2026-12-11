require 'swagger_helper'

RSpec.describe 'Stock alerts API', type: :request do
  extend ContractSchemas

  let(:admin) { create(:user, :admin) }
  let(:current_user) { admin }
  let(:Authorization) { auth_headers(current_user)['Authorization'] }

  let(:product) { create(:product, stock_quantity: 3) }
  let!(:alert) do
    StockAlert.create!(product: product, alert_type: 'low_stock', threshold: 10, current_stock: 3,
                       status: 'active', triggered_at: 1.hour.ago)
  end
  let!(:resolved) do
    StockAlert.create!(product: create(:product), alert_type: 'out_of_stock', threshold: 5, current_stock: 0,
                       status: 'resolved', triggered_at: 2.days.ago, resolved_at: 1.day.ago)
  end

  path '/api/v1/stock_alerts' do
    get 'List stock alerts (admin)' do
      tags 'Stock Alerts'
      security [{ bearerAuth: [] }]
      produces 'application/json'
      parameter name: :status, in: :query, type: :string, required: false

      list = envelope({ alerts: { type: :array, items: ref('StockAlert') }, pagination: ref('Pagination') })

      response '200', 'every alert' do
        schema(list)
        run_test! do |response|
          expect(response.parsed_body['data'].keys).to contain_exactly('alerts', 'pagination')
          expect(response.parsed_body.dig('data', 'alerts').size).to eq(2)
        end
      end

      response '200', 'by status' do
        let(:status) { 'active' }

        schema(list)
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'alerts').pluck('id')).to eq([alert.id])
        end
      end

      response '403', 'customers cannot see stock alerts' do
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

  path '/api/v1/stock_alerts/{id}' do
    parameter name: :id, in: :path, type: :integer
    let(:id) { alert.id }

    get 'Get a stock alert (admin)' do
      tags 'Stock Alerts'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'with its product' do
        schema envelope({ alert: ref('StockAlertDetail'),
                          product: { type: :object, required: %w[id name stock_quantity] } })
        run_test! do |response|
          data = response.parsed_body['data']
          expect(data['alert']).to include('severity_level' => 'medium', 'duration' => nil)
          expect(data.dig('product', 'id')).to eq(product.id)
        end
      end

      response '404', 'not found' do
        let(:id) { 0 }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    patch 'Update a stock alert (admin)' do
      tags 'Stock Alerts'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      let(:body) { { stock_alert: { status: 'dismissed', threshold: 5 } } }

      response '200', 'updated' do
        schema envelope({ alert: ref('StockAlertDetail') })
        run_test! do
          expect(alert.reload).to have_attributes(status: 'dismissed', threshold: 5)
        end
      end

      response '422', 'unknown status' do
        let(:body) { { stock_alert: { status: 'snoozed' } } }

        schema ref('ErrorResponse')
        run_test! do
          expect(alert.reload.status).to eq('active')
        end
      end

      response '403', 'customers cannot update stock alerts' do
        let(:current_user) { create(:user) }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    delete 'Delete a stock alert (admin)' do
      tags 'Stock Alerts'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'deleted' do
        run_test! do
          expect(StockAlert.exists?(alert.id)).to be false
        end
      end

      response '403', 'customers cannot delete stock alerts' do
        let(:current_user) { create(:user) }

        schema ref('ErrorResponse')
        run_test! do
          expect(StockAlert.exists?(alert.id)).to be true
        end
      end
    end
  end
end
