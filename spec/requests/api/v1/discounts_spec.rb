require 'swagger_helper'

RSpec.describe 'Discounts API', type: :request do
  extend ContractSchemas

  let(:customer) { create(:user) }
  let(:admin) { create(:user, :admin) }
  let(:current_user) { admin }
  let(:Authorization) { auth_headers(current_user)['Authorization'] }

  let!(:summer) { create(:discount, name: 'Summer', code: 'SUMMER20', value: 20) }

  path '/api/v1/discounts' do
    get 'List discounts (admin)' do
      tags 'Discounts'
      security [{ bearerAuth: [] }]
      produces 'application/json'
      parameter name: :discount_type, in: :query, type: :string, required: false

      before { create(:discount, :fixed_amount, name: 'Ten off') }

      response '200', 'all discounts' do
        schema envelope({ discounts: { type: :array, items: ref('Discount') }, pagination: ref('Pagination') })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'discounts').size).to eq(2)
        end
      end

      response '200', 'filtered by type' do
        let(:discount_type) { 'fixed_amount' }

        schema envelope({ discounts: { type: :array, items: ref('Discount') }, pagination: ref('Pagination') })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'discounts').pluck('name')).to eq(['Ten off'])
        end
      end

      response '403', 'customers cannot list discount codes' do
        let(:current_user) { customer }

        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['message']).to eq('Admin access required')
          expect(response.body).not_to include('SUMMER20')
        end
      end

      response '401', 'no token' do
        let(:Authorization) { nil }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    post 'Create discount (admin)' do
      tags 'Discounts'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: ref('DiscountRequest')

      let(:body) { { discount: { name: 'Autumn', discount_type: 'percentage', value: 15, code: 'autumn15' } } }

      response '201', 'created; applies to everything unless told otherwise' do
        schema envelope({ discount: ref('Discount') })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'discount')).to include('code' => 'AUTUMN15', 'applies_to' => 'all')
        end
      end

      response '201', 'a free-shipping discount takes nothing off the items' do
        let(:body) { { discount: { name: 'Ship free', discount_type: 'free_shipping', value: 0, code: 'SHIPFREE' } } }

        schema envelope({ discount: ref('Discount') })
        run_test!
      end

      response '201', 'a code each customer can use once' do
        let(:body) do
          { discount: { name: 'Welcome', discount_type: 'percentage', value: 10, code: 'WELCOME',
                        usage_limit_per_customer: 1 } }
        end

        schema envelope({ discount: ref('Discount') })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'discount')).to include('usage_limit_per_customer' => 1,
                                                                          'usage_limit' => nil)
        end
      end

      response '422', 'a limit per customer below 1' do
        let(:body) do
          { discount: { name: 'Welcome', discount_type: 'percentage', value: 10, code: 'WELCOME',
                        usage_limit_per_customer: 0 } }
        end

        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['errors']).to include('Usage limit per customer must be greater than 0')
        end
      end

      response '422', 'value missing' do
        let(:body) { { discount: { name: 'Autumn', discount_type: 'percentage', code: 'AUTUMN15' } } }

        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['errors']).to include("Value can't be blank")
        end
      end

      response '422', 'percentage over 100' do
        let(:body) { { discount: { name: 'Too much', discount_type: 'percentage', value: 150, code: 'TOOMUCH' } } }

        schema ref('ErrorResponse')
        run_test!
      end

      response '403', 'customers cannot create discounts' do
        let(:current_user) { customer }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/discounts/{id}' do
    parameter name: :id, in: :path, type: :integer
    let(:id) { summer.id }

    get 'Get discount (admin)' do
      tags 'Discounts'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'found' do
        schema envelope({ discount: ref('Discount') })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'discount')).to include('code' => 'SUMMER20', 'is_available' => true)
        end
      end

      response '403', 'customers cannot read a discount by id' do
        let(:current_user) { customer }

        schema ref('ErrorResponse')
        run_test!
      end

      response '404', 'not found' do
        let(:id) { 0 }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    patch 'Update discount (admin)' do
      tags 'Discounts'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: ref('DiscountRequest')

      let(:body) { { discount: { name: 'Summer sale' } } }

      response '200', 'only the fields sent change' do
        schema envelope({ discount: ref('Discount') })
        run_test! do
          expect(summer.reload).to have_attributes(name: 'Summer sale', code: 'SUMMER20', value: 20)
        end
      end

      response '200', 'null lifts the limit per customer' do
        let(:body) { { discount: { usage_limit_per_customer: nil } } }

        before { summer.update!(usage_limit_per_customer: 1) }

        schema envelope({ discount: ref('Discount') })
        run_test! { expect(summer.reload.usage_limit_per_customer).to be_nil }
      end

      response '422', 'checked together with the current values' do
        let(:body) { { discount: { value: 120 } } }

        schema ref('ErrorResponse')
        run_test! do
          expect(summer.reload.value).to eq(20)
        end
      end

      response '403', 'customers cannot update discounts' do
        let(:current_user) { customer }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    delete 'Delete discount (admin)' do
      tags 'Discounts'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'deleted' do
        run_test! do
          expect(Discount.exists?(summer.id)).to be false
        end
      end

      response '422', 'used by an order' do
        before { create(:order, discount: summer) }

        schema ref('ErrorResponse')
        run_test! do
          expect(Discount.exists?(summer.id)).to be true
        end
      end
    end
  end

  path '/api/v1/discounts/{id}/stats' do
    parameter name: :id, in: :path, type: :integer
    let(:id) { summer.id }

    get 'Discount statistics (admin)' do
      tags 'Discounts'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'usage so far' do
        before do
          summer.update!(usage_limit: 10, used_count: 2)
          create(:order, discount: summer, discount_amount: 4)
        end

        schema({ type: :object, required: %w[success data], properties: { data: ref('DiscountStats') } })
        run_test! do |response|
          stats = response.parsed_body['data']
          expect(stats).to include('remaining_usage' => 8, 'total_orders' => 1, 'total_discount_given' => '4.0')
          expect(stats['recent_usage'].first).to include('discount_amount' => '4.0')
        end
      end

      response '403', 'customers cannot read statistics' do
        let(:current_user) { customer }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/discounts/{id}/generate_codes' do
    parameter name: :id, in: :path, type: :integer
    parameter name: :body, in: :body, schema: { type: :object, properties: { quantity: { type: :integer } } }
    let(:id) { summer.id }
    let(:body) { { quantity: 3 } }

    post 'Generate single-use codes (admin)' do
      tags 'Discounts'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'

      response '201', 'codes created' do
        schema envelope({ codes: { type: :array, items: { type: :string } } })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'codes').size).to eq(3)
          expect(summer.coupons.count).to eq(3)
        end
      end

      response '422', 'quantity outside 1 to 100' do
        let(:body) { { quantity: 101 } }

        schema ref('ErrorResponse')
        run_test!
      end

      response '403', 'customers cannot generate codes' do
        let(:current_user) { customer }

        schema ref('ErrorResponse')
        run_test! do
          expect(summer.coupons).to be_empty
        end
      end
    end
  end

  path '/api/v1/discounts/validate' do
    parameter name: :body, in: :body, schema: { type: :object }
    let(:current_user) { customer }

    post 'Check a discount code' do
      tags 'Discounts'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'

      response '200', 'the code applies, in any case' do
        let(:body) { { code: 'summer20', order_amount: 150 } }

        schema envelope({ valid: { type: :boolean }, discount: ref('Discount'),
                          discount_amount: { type: :string }, final_amount: { type: :string } })
        run_test! do |response|
          expect(response.parsed_body['data']).to include('discount_amount' => '30.0', 'final_amount' => '120.0')
        end
      end

      response '200', 'a free-shipping code is valid with nothing off the items' do
        before { create(:discount, :free_shipping, code: 'SHIPFREE') }

        let(:body) { { code: 'SHIPFREE', order_amount: 50 } }

        run_test! do |response|
          expect(response.parsed_body['data']).to include('valid' => true, 'discount_amount' => '0.0')
        end
      end

      response '422', 'expired code' do
        before { create(:discount, :expired, code: 'OLD10') }

        let(:body) { { code: 'OLD10', order_amount: 150 } }

        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['message']).to eq('Invalid discount code')
        end
      end

      response '422', 'below the minimum amount' do
        before { summer.update!(minimum_amount: 200) }

        let(:body) { { code: 'SUMMER20', order_amount: 150 } }

        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['message']).to include('Minimum order amount')
        end
      end

      response '422', 'no code' do
        let(:body) { { order_amount: 150 } }

        schema ref('ErrorResponse')
        run_test!
      end

      response '401', 'no token' do
        let(:Authorization) { nil }
        let(:body) { { code: 'SUMMER20' } }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end
end
