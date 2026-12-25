require 'swagger_helper'

RSpec.describe 'Shopping cart API', type: :request do
  extend ContractSchemas

  let(:user) { create(:user) }
  let(:Authorization) { auth_headers(user)['Authorization'] }
  let(:product) { create(:product, price: 50.00, stock_quantity: 5) }
  let(:cart) { create(:cart, user: user) }

  path '/api/v1/carts' do
    get 'Get (or create) the current user cart' do
      tags 'Shopping Cart'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'cart retrieved' do
        schema envelope({ cart: ref('Cart') })

        run_test! do |response|
          expect(response.parsed_body.dig('data', 'cart', 'user_id')).to eq(user.id)
        end
      end

      response '401', 'missing token' do
        let(:Authorization) { nil }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/carts/{cart_id}/items' do
    parameter name: :cart_id, in: :path, type: :integer

    post 'Add a product to the cart' do
      tags 'Shopping Cart'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: {
        type: :object,
        properties: { cart_item: { type: :object, properties: { product_id: { type: :integer },
                                                                product_variant_id: { type: :integer },
                                                                quantity: { type: :integer } } } }
      }

      let(:cart_id) { cart.id }
      let(:quantity) { 2 }
      let(:body) { { cart_item: { product_id: product.id, quantity: quantity } } }

      context 'with variants' do
        let(:small) { create(:product_variant, product: product, price: 40.00, stock_quantity: 3) }
        let(:large) { create(:product_variant, product: product, price: 60.00, stock_quantity: 3) }
        let(:variant_id) { large.id }
        let(:body) { { cart_item: { product_id: product.id, product_variant_id: variant_id, quantity: quantity } } }

        response '201', 'a second variant of the same product gets its own line' do
          before { cart.add_product(product, 1, variant: small) }

          schema envelope({ cart: ref('Cart'), cart_items: { type: :array, items: ref('CartItem') } })

          run_test! do |response|
            lines = cart.cart_items.order(:id).pluck(:product_variant_id, :quantity, :unit_price)
            expect(lines).to eq([[small.id, 1, 40.00], [large.id, 2, 60.00]])
            expect(cart.reload.total_amount).to eq(160.00)
            expect(response.parsed_body.dig('data', 'cart_items').pluck('product_variant_id'))
              .to contain_exactly(small.id, large.id)
          end
        end

        response '201', 'the same variant again raises the quantity of its line' do
          let(:quantity) { 1 }

          before { cart.add_product(product, 2, variant: large) }

          schema envelope({ cart: ref('Cart'), cart_items: { type: :array, items: ref('CartItem') } })

          run_test! do
            expect(cart.cart_items.reload.sole).to have_attributes(product_variant_id: large.id, quantity: 3)
          end
        end

        response '422', "more than the variant's stock" do
          let(:quantity) { 4 }

          schema ref('ErrorResponse')
          run_test! do |response|
            expect(response.parsed_body['message']).to eq('Only 3 items available in stock')
            expect(cart.cart_items).to be_empty
          end
        end

        response '422', "the line would exceed the variant's stock" do
          before { cart.add_product(product, 2, variant: large) }

          schema ref('ErrorResponse')
          run_test! do |response|
            expect(response.parsed_body['message']).to eq('Only 3 items available in stock')
            expect(cart.cart_items.reload.sole.quantity).to eq(2)
          end
        end

        response '422', 'a product with variants added without one' do
          let(:body) { { cart_item: { product_id: product.id, quantity: 1 } } }

          before { large }

          schema ref('ErrorResponse')
          run_test! do |response|
            expect(response.parsed_body['message']).to eq('Select a variant for this product')
          end
        end

        response '422', "another product's variant" do
          let(:variant_id) { create(:product_variant).id }

          schema ref('ErrorResponse')
          run_test! do |response|
            expect(response.parsed_body['message']).to eq('Variant not found')
            expect(cart.cart_items).to be_empty
          end
        end

        response '422', 'an inactive variant' do
          let(:variant_id) { create(:product_variant, product: product, is_active: false).id }

          schema ref('ErrorResponse')
          run_test! do |response|
            expect(response.parsed_body['message']).to eq('Variant is not available')
          end
        end

        response '422', 'an out-of-stock variant' do
          let(:variant_id) { create(:product_variant, product: product, stock_quantity: 0).id }

          schema ref('ErrorResponse')
          run_test! do |response|
            expect(response.parsed_body['message']).to eq('Product is out of stock')
          end
        end
      end

      response '201', 'item added' do
        schema envelope({ cart: ref('Cart'), cart_items: { type: :array, items: ref('CartItem') } })

        run_test! do
          expect(cart.cart_items.sole).to have_attributes(product_id: product.id, quantity: 2)
          expect(cart.reload.total_amount).to eq(100.00)
        end
      end

      response '422', 'more than the available stock' do
        let(:quantity) { 6 }

        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['message']).to eq('Only 5 items available in stock')
          expect(cart.cart_items).to be_empty
        end
      end

      response '422', 'a quantity below one' do
        let(:quantity) { 0 }

        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['message']).to eq('Quantity must be a positive whole number')
        end
      end

      response '422', 'product is out of stock' do
        let(:product) { create(:product, :out_of_stock) }

        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['message']).to eq('Product is out of stock')
        end
      end

      response '404', "another user's cart" do
        let(:cart_id) { create(:cart).id }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/carts/{cart_id}/items/{id}' do
    parameter name: :cart_id, in: :path, type: :integer
    parameter name: :id, in: :path, type: :integer

    let(:cart_id) { cart.id }
    let(:cart_item) { create(:cart_item, cart: cart, product: product, quantity: 1) }
    let(:id) { cart_item.id }

    patch 'Change the quantity of a cart item' do
      tags 'Shopping Cart'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: {
        type: :object,
        properties: { cart_item: { type: :object, properties: { quantity: { type: :integer } } } }
      }

      let(:body) { { cart_item: { quantity: 3 } } }

      response '200', 'quantity updated' do
        schema envelope({ cart: ref('Cart'), cart_items: { type: :array, items: ref('CartItem') } })

        run_test! do
          expect(cart_item.reload.quantity).to eq(3)
          expect(cart.reload.total_amount).to eq(150.00)
        end
      end

      context 'when the cart holds two variants of the product' do
        let(:small) { create(:product_variant, product: product, price: 40.00, stock_quantity: 2) }
        let(:large) { create(:product_variant, product: product, price: 60.00, stock_quantity: 5) }
        let!(:cart_item) { create(:cart_item, cart: cart, product: product, product_variant: large, quantity: 1) }
        let!(:other_item) { create(:cart_item, cart: cart, product: product, product_variant: small, quantity: 1) }

        response '200', 'only the chosen line changes, checked against its own stock' do
          let(:body) { { cart_item: { quantity: 4 } } }

          schema envelope({ cart: ref('Cart'), cart_items: { type: :array, items: ref('CartItem') } })

          run_test! do
            expect(cart_item.reload.quantity).to eq(4)
            expect(other_item.reload.quantity).to eq(1)
            expect(cart.reload.total_amount).to eq(280.00)
          end
        end

        response '422', "more than the line's variant stock" do
          let(:id) { other_item.id }
          let(:body) { { cart_item: { quantity: 3 } } }

          schema ref('ErrorResponse')
          run_test! do |response|
            expect(response.parsed_body['message']).to eq('Only 2 items available in stock')
            expect(other_item.reload.quantity).to eq(1)
          end
        end
      end

      response '200', 'a quantity of zero removes the line' do
        let(:body) { { cart_item: { quantity: 0 } } }

        schema envelope({ cart: ref('Cart'), cart_items: { type: :array, items: ref('CartItem') } })

        run_test! do
          expect(cart.cart_items.reload).to be_empty
          expect(cart.reload.total_amount).to eq(0)
        end
      end
    end

    delete 'Remove an item from the cart' do
      tags 'Shopping Cart'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'item removed' do
        schema envelope({ cart: ref('Cart'), cart_items: { type: :array, items: ref('CartItem') } })

        run_test! do
          expect(cart.cart_items.reload).to be_empty
          expect(cart.reload.total_amount).to eq(0)
        end
      end

      response '200', 'removes only the chosen variant line' do
        let(:large) { create(:product_variant, product: product, price: 60.00) }
        let(:cart_item) { create(:cart_item, cart: cart, product: product, product_variant: large, quantity: 1) }
        let!(:other_item) { create(:cart_item, cart: cart, product: product, quantity: 1) }

        schema envelope({ cart: ref('Cart'), cart_items: { type: :array, items: ref('CartItem') } })

        run_test! do
          expect(cart.cart_items.reload).to contain_exactly(other_item)
          expect(cart.reload.total_amount).to eq(50.00)
        end
      end
    end
  end
end
