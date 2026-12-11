require 'swagger_helper'

RSpec.describe 'Shipping and tax API', type: :request do
  extend ContractSchemas

  let(:customer) { create(:user) }
  let(:current_user) { customer }
  let(:Authorization) { auth_headers(current_user)['Authorization'] }

  let(:product) { create(:product, price: 50, stock_quantity: 10) }
  let!(:standard) { create(:shipping_method, name: 'Standard', base_cost: 5, handling_fee: 1) }
  let(:fill_cart) { customer.cart.add_product(product, 2) }

  before do
    create(:shipping_method, :inactive, name: 'Retired')
    ShippingZone.create!(name: 'United States', country_code: 'US', base_cost: 4, cost_per_kg: 1)
    create(:tax_rate, name: 'US VAT', country_code: 'US', tax_rate: 10)
  end

  path '/api/v1/shipping/methods' do
    get 'List active shipping methods' do
      tags 'Shipping'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'active methods only' do
        schema({ type: :object, required: %w[success data],
                 properties: { data: { type: :array, items: ref('ShippingMethod') } } })
        run_test! do |response|
          expect(response.parsed_body['data'].pluck('name', 'total_cost')).to eq([['Standard', 6.0]])
        end
      end

      response '401', 'no token' do
        let(:Authorization) { nil }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/shipping/calculate' do
    get 'Shipping cost of my cart' do
      tags 'Shipping'
      security [{ bearerAuth: [] }]
      produces 'application/json'
      parameter name: :shipping_method_id, in: :query, type: :integer, required: false
      parameter name: :country_code, in: :query, type: :string, required: false

      let(:shipping_method_id) { standard.id }
      let(:country_code) { 'US' }

      response '200', 'priced for the destination' do
        before { fill_cart }

        schema envelope({ shipping_cost: { type: :string }, base_cost: { type: :string },
                          free_shipping: { type: :boolean }, shipping_method: { type: :object },
                          weight: { type: :string } })
        run_test! do |response|
          data = response.parsed_body['data']
          expect(data['free_shipping']).to be false
          expect(data.dig('shipping_method', 'id')).to eq(standard.id)
          expect(data['shipping_cost'].to_d).to be_positive
        end
      end

      response '400', 'empty cart' do
        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['message']).to eq('Cart is empty')
        end
      end

      response '400', 'no country' do
        before { fill_cart }

        let(:country_code) { nil }

        schema ref('ErrorResponse')
        run_test!
      end

      response '422', 'no zone covers the destination' do
        before { fill_cart }

        let(:country_code) { 'FR' }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/shipping/zones' do
    get 'List shipping zones (admin)' do
      tags 'Shipping'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'every zone' do
        let(:current_user) { create(:user, :admin) }

        schema({ type: :object, required: %w[success data],
                 properties: { data: { type: :array, items: ref('ShippingZone') } } })
        run_test! do |response|
          expect(response.parsed_body['data'].pluck('country_code')).to eq(['US'])
        end
      end

      response '403', 'customers cannot list zones' do
        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/tax/calculate' do
    get 'Tax on my cart' do
      tags 'Tax'
      security [{ bearerAuth: [] }]
      produces 'application/json'
      parameter name: :country_code, in: :query, type: :string, required: false

      let(:country_code) { 'US' }

      response '200', 'tax on the cart' do
        before { fill_cart }

        schema envelope({ tax_amount: { type: :string }, tax_rate: { type: :object, required: %w[id name rate type] },
                          tax_breakdown: { type: :array } })
        run_test! do |response|
          data = response.parsed_body['data']
          expect(data['tax_amount']).to eq('10.0')
          expect(data['tax_breakdown'].first).to include('product_id' => product.id, 'subtotal' => '100.0')
        end
      end

      response '400', 'empty cart' do
        schema ref('ErrorResponse')
        run_test!
      end

      response '422', 'no rate for the destination' do
        before { fill_cart }

        let(:country_code) { 'FR' }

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

  path '/api/v1/tax/rates' do
    get 'List active tax rates (admin)' do
      tags 'Tax'
      security [{ bearerAuth: [] }]
      produces 'application/json'
      parameter name: :country_code, in: :query, type: :string, required: false

      before { create(:tax_rate, name: 'Old', country_code: 'US', is_active: false) }

      response '200', 'active rates for a country' do
        let(:current_user) { create(:user, :admin) }
        let(:country_code) { 'US' }

        schema({ type: :object, required: %w[success data],
                 properties: { data: { type: :array, items: ref('TaxRate') } } })
        run_test! do |response|
          expect(response.parsed_body['data'].pluck('name', 'tax_rate')).to eq([['US VAT', 10.0]])
        end
      end

      response '403', 'customers cannot list tax rates' do
        schema ref('ErrorResponse')
        run_test!
      end
    end
  end
end
