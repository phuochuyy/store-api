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

  path '/api/v1/checkout' do
    post 'Place an order from my cart' do
      tags 'Checkout'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: 'Idempotency-Key', in: :header, type: :string
      parameter name: :body, in: :body, schema: {
        type: :object,
        required: %w[cart_id shipping_address_id shipping_method_id],
        properties: { cart_id: { type: :integer }, shipping_address_id: { type: :integer },
                      shipping_method_id: { type: :integer }, discount_code: { type: :string } }
      }

      let(:'Idempotency-Key') { 'key-1' }
      let(:discount) { create(:discount, value: 10) }
      let(:discount_code) { discount.code }
      let(:body) do
        { cart_id: cart.id, shipping_address_id: address.id, shipping_method_id: shipping_method.id,
          discount_code: discount_code }.compact
      end

      def checkout_again(key: 'key-1', params: body)
        post '/api/v1/checkout', params: params.to_json, headers: auth_headers(customer).merge('Idempotency-Key' => key)
      end

      def expect_nothing_written
        expect([Order.count, IdempotencyKey.count]).to eq([0, 0])
        expect(large.reload).to have_attributes(stock_quantity: 5)
        expect(discount.reload).to have_attributes(used_count: 0)
        expect(cart.reload).to be_active
      end

      response '201', 'the order, with every amount and the address' do
        schema envelope({ order: ref('Order'), order_items: { type: :array, items: ref('OrderItem') } })

        run_test! do |response|
          order = customer.orders.sole
          # The same amounts as the preview: 120 - 12 + 12 + 12.
          expect(order).to have_attributes(
            cart_id: cart.id, status: 'pending', payment_status: 'unpaid', currency: 'USD', discount_id: discount.id,
            discount_amount: 12, shipping_cost: 12, shipping_weight: 2, tax_amount: 12, tax_rate_value: 10,
            total_amount: 132, customer_email: customer.email
          )
          expect(order.order_items.sole).to have_attributes(product_variant_id: large.id, quantity: 2, unit_price: 60)
          expect(large.reload.stock_quantity).to eq(3)
          expect(discount.reload.used_count).to eq(1)
          expect(cart.reload).to be_completed

          # A copy: editing the saved address does not change where the order goes.
          address.update!(city: 'Oakland')
          expect(order.reload.shipping_address_snapshot).to include('city' => 'San Francisco', 'country' => 'US')
          expect(response.parsed_body.dig('data', 'order', 'shipping_address', 'full_name')).to eq('Jane Doe')
        end
      end

      response '201', 'the same request again answers the same order' do
        schema envelope({ order: ref('Order') })

        run_test! do |first|
          first_body = first.body
          checkout_again

          expect(response).to have_http_status(:created)
          expect(response.headers['Idempotent-Replayed']).to eq('true')
          expect(response.body).to eq(first_body)
          expect(Order.count).to eq(1)
          expect(large.reload.stock_quantity).to eq(3)

          checkout_again(params: body.merge(shipping_method_id: 0))
          expect(response).to have_http_status(:unprocessable_content)
          expect(response.parsed_body['message']).to include('already used for a different request')

          checkout_again(key: 'key-2')
          expect(response).to have_http_status(:not_found)
          expect(Order.count).to eq(1)
        end
      end

      response '201', 'a free-shipping code: removing it later puts the shipping cost back' do
        let(:discount) { create(:discount, :free_shipping) }

        schema envelope({ order: ref('Order') })
        run_test! do
          order = customer.orders.sole
          expect(order.total_amount).to eq(132)

          order.remove_discount
          expect(order.reload.total_amount).to eq(144)
        end
      end

      response '422', 'out of stock part-way: everything is rolled back, and the key can be used again' do
        let(:mug) { create(:product, stock_quantity: 3) }

        before do
          cart.add_product(mug, 1)
          # Passes the quote, then fails once the first item is already reserved.
          allow_any_instance_of(Product).to receive(:reduce_stock).and_return(false)
        end

        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['errors'].sole).to include('Failed to reduce stock')
          expect_nothing_written

          allow_any_instance_of(Product).to receive(:reduce_stock).and_call_original
          checkout_again
          expect(Order.count).to eq(1)
        end
      end

      response '422', 'a line that cannot be ordered' do
        before { large.update!(is_active: false) }

        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body).to include('message' => 'Some items cannot be ordered',
                                                  'errors' => ['This variant is no longer available'])
          expect_nothing_written
        end
      end

      response '422', 'the last use of the code went to someone else meanwhile' do
        before { allow_any_instance_of(Discount).to receive(:claim_usage!).and_return(false) }

        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['message']).to eq('Discount usage limit reached')
          expect_nothing_written
        end
      end

      response '422', 'no phone number to reach the customer' do
        before do
          address.update!(phone: nil)
          customer.update!(phone: nil)
        end

        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['errors']).to eq(["Customer phone can't be blank"])
          expect_nothing_written
        end
      end

      response '400', 'no Idempotency-Key' do
        let(:'Idempotency-Key') { '' }

        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['message']).to include('Idempotency-Key header is required')
          expect_nothing_written
        end
      end

      response '401', 'no token' do
        let(:Authorization) { nil }

        schema ref('ErrorResponse')
        run_test!
      end

      response '404', "another customer's cart" do
        let(:cart) { create(:cart) }

        schema ref('ErrorResponse')
        run_test! { expect(Order.count).to eq(0) }
      end
    end
  end

  describe 'a cart that was ordered' do
    before { cart.completed! }

    let(:item) { cart.cart_items.sole }

    def call_api(verb, path, body = {})
      public_send(verb, "/api/v1/carts/#{cart.id}#{path}", params: body.to_json, headers: auth_headers(customer))
      response
    end

    it 'can no longer be changed or reopened' do
      responses = [
        call_api(:patch, '', { cart: { status: 'active' } }),
        call_api(:delete, '/clear'),
        call_api(:post, '/items', { cart_item: { product_id: shirt.id, product_variant_id: large.id } }),
        call_api(:patch, "/items/#{item.id}", { cart_item: { quantity: 1 } }),
        call_api(:delete, "/items/#{item.id}")
      ].map { |response| response.parsed_body['message'] }

      expect(responses).to all(eq('Cart was already ordered'))
      expect(cart.reload).to be_completed
      expect(item.reload.quantity).to eq(2)
    end
  end

  it 'only the checkout completes a cart' do
    patch "/api/v1/carts/#{cart.id}", params: { cart: { status: 'completed' } }.to_json, headers: auth_headers(customer)

    expect(response).to have_http_status(:unprocessable_content)
    expect(cart.reload).to be_active
  end
end
