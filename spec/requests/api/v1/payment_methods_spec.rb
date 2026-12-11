require 'swagger_helper'

# Every action used to answer 500 (KI-037); these contract specs keep the endpoints and their
# Swagger documentation in step.
RSpec.describe 'Payment methods API', type: :request do
  extend ContractSchemas

  let(:customer) { create(:user) }
  let(:admin) { create(:user, :admin) }
  let(:current_user) { customer }
  let(:Authorization) { auth_headers(current_user)['Authorization'] }

  let!(:card) { create(:payment_method, name: 'Card', processing_fee_percentage: 2.5, processing_fee_fixed: 0.3) }
  let!(:cod) { create(:payment_method, :cash_on_delivery, gateway_config: nil) }
  let!(:retired) { create(:payment_method, :inactive, name: 'Retired') }

  def self.method_envelope
    envelope({ payment_method: ref('PaymentMethod') })
  end

  path '/api/v1/payments/methods' do
    get 'List the active payment methods' do
      tags 'Payment Methods'
      security [{ bearerAuth: [] }]
      produces 'application/json'
      parameter name: :gateway_type, in: :query, type: :string, required: false

      response '200', 'active methods only, by name' do
        schema envelope({ payment_methods: { type: :array, items: ref('PaymentMethod') } })
        run_test! do |response|
          names = response.parsed_body.dig('data', 'payment_methods').pluck('name')
          expect(names).to eq(['Card', 'Cash on Delivery'])
        end
      end

      response '200', 'filtered by gateway type' do
        let(:gateway_type) { 'cash_on_delivery' }

        schema envelope({ payment_methods: { type: :array, items: ref('PaymentMethod') } })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'payment_methods').pluck('id')).to eq([cod.id])
        end
      end

      response '401', 'no token' do
        let(:Authorization) { nil }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    post 'Create a payment method (admin)' do
      tags 'Payment Methods'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      let(:body) do
        { payment_method: { name: 'PayPal', gateway_type: 'paypal', processing_fee_percentage: 3.4,
                            processing_fee_fixed: 0.35, gateway_config: { client_id: 'sandbox' } } }
      end

      response '201', 'created' do
        let(:current_user) { admin }

        schema method_envelope
        run_test! do
          expect(PaymentMethod.find_by(name: 'PayPal')).to have_attributes(gateway_type: 'paypal', is_active: true)
        end
      end

      response '422', 'invalid' do
        let(:current_user) { admin }
        let(:body) { { payment_method: { name: 'Card', gateway_type: 'stripe' } } }

        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['errors']).to include('Name has already been taken')
        end
      end

      response '403', 'customers cannot create payment methods' do
        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['message']).to eq('Admin access required')
          expect(PaymentMethod.exists?(name: 'PayPal')).to be false
        end
      end
    end
  end

  path '/api/v1/payments/methods/{id}' do
    parameter name: :id, in: :path, type: :integer
    let(:id) { card.id }

    get 'Show a payment method' do
      tags 'Payment Methods'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'found' do
        schema method_envelope
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'payment_method')).to include(
            'gateway_type' => 'stripe', 'processing_fee_percentage' => '2.5', 'supports_refunds' => true
          )
        end
      end

      response '404', 'not found' do
        let(:id) { 0 }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    patch 'Update a payment method (admin)' do
      tags 'Payment Methods'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      let(:body) { { payment_method: { processing_fee_percentage: 2.9 } } }

      response '200', 'updated' do
        let(:current_user) { admin }

        schema method_envelope
        run_test! do
          expect(card.reload.processing_fee_percentage).to eq(2.9)
        end
      end

      response '422', 'invalid' do
        let(:current_user) { admin }
        let(:body) { { payment_method: { processing_fee_percentage: 150 } } }

        schema ref('ErrorResponse')
        run_test! do
          expect(card.reload.processing_fee_percentage).to eq(2.5)
        end
      end

      response '403', 'customers cannot update payment methods' do
        schema ref('ErrorResponse')
        run_test!
      end
    end

    delete 'Deactivate a payment method (admin)' do
      tags 'Payment Methods'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'deactivated; payments made with it keep it' do
        let(:current_user) { admin }

        before { create(:payment, payment_method: card) }

        schema method_envelope
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'payment_method', 'is_active')).to be false
          expect(card.reload.is_active).to be false
          expect(card.payments.count).to eq(1)
        end
      end

      response '403', 'customers cannot deactivate payment methods' do
        schema ref('ErrorResponse')
        run_test! do
          expect(card.reload.is_active).to be true
        end
      end
    end
  end

  path '/api/v1/payments/methods/{id}/stats' do
    parameter name: :id, in: :path, type: :integer
    let(:id) { card.id }

    get 'Statistics of a payment method (admin)' do
      tags 'Payment Methods'
      security [{ bearerAuth: [] }]
      produces 'application/json'
      parameter name: :period, in: :query, type: :string, required: false,
                description: 'day, week, month (default) or year'

      response '200', 'statistics over the period' do
        let(:current_user) { admin }
        let(:period) { 'week' }

        before do
          create(:payment, payment_method: card, status: 'completed', amount: 100)
          create(:payment, payment_method: card, status: 'failed', amount: 50)
        end

        schema envelope({ payment_method: ref('PaymentMethod'), stats: ref('PaymentMethodStats') })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'stats')).to include(
            'total_transactions' => 2, 'successful_transactions' => 1, 'success_rate' => 50.0, 'period' => 'week'
          )
        end
      end

      response '403', 'customers cannot read statistics' do
        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/payments/methods/{id}/validate_config' do
    parameter name: :id, in: :path, type: :integer

    post 'Check the configuration of a payment method (admin)' do
      tags 'Payment Methods'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      let(:current_user) { admin }

      response '200', 'a valid configuration' do
        let(:id) { cod.id }

        schema envelope({ payment_method: ref('PaymentMethod'), is_valid: { type: :boolean },
                          errors: { type: :array, items: { type: :string } } })
        run_test! do |response|
          expect(response.parsed_body['data']).to include('is_valid' => true, 'errors' => [])
        end
      end

      response '200', 'an online method without a gateway configuration' do
        let(:id) { create(:payment_method, name: 'Bare', gateway_config: nil).id }

        schema envelope({ payment_method: ref('PaymentMethod'), is_valid: { type: :boolean },
                          errors: { type: :array, items: { type: :string } } })
        run_test! do |response|
          expect(response.parsed_body['data']).to include('is_valid' => false,
                                                          'errors' => ['Gateway configuration is missing'])
        end
      end

      response '403', 'customers cannot check configurations' do
        let(:id) { card.id }
        let(:current_user) { customer }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/payments/methods/calculate_fees' do
    post 'Calculate the processing fee of an amount' do
      tags 'Payment Methods'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: {
        type: :object,
        required: %w[payment_method_id amount],
        properties: { payment_method_id: { type: :integer }, amount: { type: :number } }
      }

      let(:body) { { payment_method_id: card.id, amount: 100 } }

      response '200', '2.5% + 0.30 of 100' do
        schema envelope({ original_amount: { type: :string }, processing_fee: { type: :string },
                          total_amount: { type: :string }, fee_breakdown: { type: :object },
                          payment_method: ref('PaymentMethod') })
        run_test! do |response|
          expect(response.parsed_body['data']).to include(
            'original_amount' => '100.0', 'processing_fee' => '2.8', 'total_amount' => '102.8',
            'fee_breakdown' => { 'percentage_fee' => '2.5', 'fixed_fee' => '0.3' }
          )
        end
      end

      response '400', 'amount missing or not positive' do
        let(:body) { { payment_method_id: card.id, amount: 0 } }

        schema ref('ErrorResponse')
        run_test!
      end

      response '404', 'inactive or unknown payment method' do
        let(:body) { { payment_method_id: retired.id, amount: 100 } }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end
end
