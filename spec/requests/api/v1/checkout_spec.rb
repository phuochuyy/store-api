require 'swagger_helper'

RSpec.describe 'Checkout API', type: :request do
  extend ContractSchemas

  let(:customer) { create(:user) }
  let(:Authorization) { auth_headers(customer)['Authorization'] }

  let(:shirt) { create(:product, price: 50, stock_quantity: 10, weight: 1) }
  let(:large) { create(:product_variant, product: shirt, price: 60, stock_quantity: 5) }
  let(:cart) { create(:cart, user: customer) }
  let(:address) { create(:user_address, user: customer) }
  let(:shipping_method) { create(:shipping_method, base_cost: 5, handling_fee: 1) }

  before do
    create(:shipping_zone, base_cost: 4, cost_per_kg: 1)
    create(:tax_rate, country_code: 'US', tax_rate: 10)
    cart.add_product(shirt, 2, variant: large)
  end

  path '/api/v1/checkout/preview' do
    post 'Preview the price of my cart' do
      tags 'Checkout'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: {
        type: :object,
        required: %w[cart_id shipping_address_id shipping_method_id],
        properties: { cart_id: { type: :integer }, shipping_address_id: { type: :integer },
                      shipping_method_id: { type: :integer }, discount_code: { type: :string } }
      }

      let(:discount_code) { nil }
      let(:body) do
        { cart_id: cart.id, shipping_address_id: address.id, shipping_method_id: shipping_method.id,
          discount_code: discount_code }.compact
      end

      def data = response.parsed_body['data']

      # The amounts as numbers, to compare them whatever their decimal notation.
      def amounts
        data['quote'].slice('subtotal', 'discount_amount', 'shipping_cost', 'tax_amount', 'total')
                     .transform_values(&:to_d)
      end

      quote_schema = envelope({ quote: ref('CheckoutQuote'), can_checkout: { type: :boolean },
                                warnings: { type: :array, items: ref('CheckoutWarning') } })

      response '200', 'the quote; nothing is written' do
        let(:discount) { create(:discount, value: 10) }
        let(:discount_code) { " #{discount.code.downcase} " }

        schema quote_schema
        run_test! do
          # Shipping: 5 + 1 for the method, 4 for the zone, 2 kg at 1. Tax: 10% of the subtotal.
          expect(amounts).to eq('subtotal' => 120, 'discount_amount' => 12, 'shipping_cost' => 12,
                                'tax_amount' => 12, 'total' => 132)
          expect(data['quote']).to include('currency' => 'USD', 'discount_code' => discount.code)
          expect(data['quote']['items'].sole).to include('product_variant_id' => large.id, 'unit_price' => '60.0')
          expect(data).to include('warnings' => [], 'can_checkout' => true)

          expect(Order.count).to eq(0)
          expect(large.reload.stock_quantity).to eq(5)
          expect(discount.reload.used_count).to eq(0)
          expect(cart.reload).to be_active
        end
      end

      response '200', "a changed price: today's price is quoted, with a warning" do
        before { large.update!(price: 70) }

        schema quote_schema
        run_test! do
          expect(amounts['subtotal']).to eq(140)
          expect(data['warnings'].sole).to include('code' => 'price_changed', 'blocking' => false)
          expect(data['can_checkout']).to be(true)
        end
      end

      response '200', 'lines that cannot be ordered block the checkout' do
        let(:mug) { create(:product, stock_quantity: 3) }

        before do
          cart.add_product(mug, 3)
          cart.add_product(shirt, 1)
          mug.update!(stock_quantity: 1)
          create(:product_variant, product: shirt)
          large.update!(is_active: false)
        end

        schema quote_schema
        run_test! do
          expect(data['warnings'].pluck('code', 'blocking'))
            .to eq([['variant_unavailable', true], ['insufficient_stock', true], ['variant_required', true]])
          expect(data['can_checkout']).to be(false)
        end
      end

      response '200', 'a free-shipping code takes the shipping cost off' do
        let(:discount_code) { create(:discount, :free_shipping).code }

        schema quote_schema
        run_test! do
          expect(amounts).to include('discount_amount' => 12, 'shipping_cost' => 12, 'total' => 132)
          expect(data['quote']['free_shipping']).to be(true)
        end
      end

      response '422', 'a free-shipping code when shipping is already free' do
        let(:discount_code) { create(:discount, :free_shipping).code }

        before { ShippingZone.sole.update!(free_shipping_threshold: 100) }

        schema ref('ErrorResponse')
        run_test! { expect(response.parsed_body['message']).to eq('No discount applicable') }
      end

      response '200', 'no tax where the shop has no rate' do
        before { TaxRate.delete_all }

        schema quote_schema
        run_test! { expect(amounts).to include('tax_amount' => 0, 'total' => 132) }
      end

      response '422', 'the tax cannot be calculated' do
        before do
          allow(Tax::TaxCalculatorService).to receive(:calculate)
            .and_return({ success: false, error: 'Failed to calculate tax' })
        end

        schema ref('ErrorResponse')
        run_test! { expect(response.parsed_body['message']).to eq('Failed to calculate tax') }
      end

      response '422', 'an empty cart' do
        before { cart.clear }

        schema ref('ErrorResponse')
        run_test! { expect(response.parsed_body['message']).to eq('Cart is empty') }
      end

      response '422', 'an address without a valid country code' do
        before { address.update!(country: 'United States') }

        schema ref('ErrorResponse')
        run_test! do
          expect(response.parsed_body['message']).to eq('Shipping address is not valid')
          expect(response.parsed_body['errors'].sole).to include('ISO 3166-1')
        end
      end

      response '422', 'the shop does not ship to the address' do
        before { address.update!(country: 'FR') }

        schema ref('ErrorResponse')
        run_test! { expect(response.parsed_body['message']).to include('Shipping zone not found') }
      end

      response '422', 'an unknown discount code' do
        let(:discount_code) { 'NOPE' }

        schema ref('ErrorResponse')
        run_test! { expect(response.parsed_body['message']).to eq('Invalid discount code') }
      end

      response '422', 'a free-shipping code with no use left' do
        let(:discount_code) { create(:discount, :free_shipping, usage_limit: 1, used_count: 1).code }

        schema ref('ErrorResponse')
        run_test! { expect(response.parsed_body['message']).to eq('Discount usage limit reached') }
      end

      response '400', 'a missing parameter' do
        let(:body) { { cart_id: cart.id } }

        schema ref('ErrorResponse')
        run_test!
      end

      response '401', 'no token' do
        let(:Authorization) { nil }

        schema ref('ErrorResponse')
        run_test!
      end

      response '404', "another customer's cart" do
        let(:cart) { create(:cart) }

        schema ref('ErrorResponse')
        run_test!
      end

      response '404', 'a cart that was already ordered' do
        before { cart.completed! }

        schema ref('ErrorResponse')
        run_test!
      end

      response '404', "another customer's address" do
        let(:address) { create(:user_address) }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end
end
