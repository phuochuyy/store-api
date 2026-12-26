require 'rails_helper'

# Customers and guests find and buy active products only; admins find them all.
RSpec.describe 'Product status', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:customer) { create(:user) }
  let(:category) { create(:category) }
  let(:brand) { create(:brand) }
  let!(:active) { create(:product, name: 'Active', category: category, brand: brand) }
  let!(:draft) { create(:product, name: 'Draft', category: category, brand: brand, status: 'draft') }
  let!(:archived) { create(:product, name: 'Archived', category: category, brand: brand, status: 'archived') }

  def api(verb, path, as: nil, body: nil)
    public_send(verb, "/api/v1#{path}", params: body&.to_json, headers: as ? auth_headers(as) : {})
    response.parsed_body['data']
  end

  def names(products) = products.pluck('name')

  describe 'finding products' do
    ['', '/search'].each do |path|
      it "GET /products#{path} shows guests and customers active products, whatever status they ask for" do
        expect(names(api(:get, "/products#{path}?status=draft")['products'])).to eq(['Active'])
        expect(names(api(:get, "/products#{path}?status=draft", as: customer)['products'])).to eq(['Active'])
      end

      it "GET /products#{path} shows admins all of them, or those with a status" do
        expect(names(api(:get, "/products#{path}", as: admin)['products'])).to match_array(%w[Active Draft Archived])
        expect(names(api(:get, "/products#{path}?status=draft", as: admin)['products'])).to eq(['Draft'])
      end
    end

    it 'treats a bad token on a public page as a guest' do
      get '/api/v1/products', headers: { 'Authorization' => 'Bearer nonsense' }

      expect(response).to have_http_status(:ok)
      expect(names(response.parsed_body.dig('data', 'products'))).to eq(['Active'])
    end

    it 'opens an active product without mentioning the others' do
      expect(api(:get, "/products/#{active.id}")['related_products']).to eq([])
      expect(names(api(:get, "/products/#{active.id}",
                       as: admin)['related_products'])).to match_array(%w[Draft Archived])
    end

    it 'lists and counts active products in a category and a brand' do
      shown = api(:get, "/categories/#{category.id}", as: customer)

      expect(names(shown['products'])).to eq(['Active'])
      expect(shown.dig('category', 'products_count')).to eq(1)
      expect(api(:get, '/brands', as: customer)['brands'].sole['products_count']).to eq(1)
    end
  end

  describe 'every way to reach a product that is not on sale' do
    [
      [:get, ''], [:get, '/variants'], [:get, '/reviews'], [:post, '/add_to_wishlist'],
      [:post, '/reviews', { review: { rating: 5, title: 'Good', content: 'Very good indeed' } }]
    ].each do |verb, path, body|
      it "#{verb.upcase} /products/:id#{path} answers 404" do
        [draft, archived].each do |product|
          api(verb, "/products/#{product.id}#{path}", as: customer, body: body)
          expect(response).to have_http_status(:not_found)
          expect(response.body).not_to include(product.name)
        end
      end
    end

    it 'cannot be wished for or compared' do
      api(:post, '/products/wishlists', as: customer, body: { product_id: draft.id })
      expect(response).to have_http_status(:not_found)
      api(:post, '/products/comparisons', as: customer, body: { product_ids: [active.id, draft.id] })
      expect(response).to have_http_status(:not_found)
    end

    it 'leaves the wishlist, comparisons and reviews of customers, and comes back with the product' do
      other = create(:product, name: 'Other')
      api(:post, '/products/wishlists', as: customer, body: { product_id: other.id })
      api(:post, '/products/comparisons', as: customer, body: { product_ids: [active.id, other.id] })
      ProductReview.create!(product: other, user: admin, rating: 5, title: 'Good', content: 'Very good indeed',
                            status: 'approved')
      seen = lambda do
        [api(:get, '/products/wishlists', as: customer)['wishlists'].map { |item| item.dig('product', 'name') },
         names(api(:get, '/products/comparisons', as: customer)['comparisons'].sole['products']),
         api(:get, '/products/reviews', as: customer)['reviews'].map { |review| review.dig('product', 'name') }]
      end
      expect(seen.call).to eq([['Other'], %w[Active Other], ['Other']])

      other.archived!
      expect(seen.call).to eq([[], ['Active'], []])

      other.active!
      expect(seen.call).to eq([['Other'], %w[Active Other], ['Other']])
    end
  end

  describe 'buying' do
    let(:cart) { create(:cart, user: customer) }
    let(:order) do
      { cart_id: cart.id, shipping_address_id: create(:user_address, user: customer).id,
        shipping_method_id: create(:shipping_method).id }
    end

    before { create(:shipping_zone) }

    it 'cannot be added to a cart' do
      api(:post, "/carts/#{cart.id}/items", as: customer, body: { cart_item: { product_id: draft.id, quantity: 1 } })

      expect(response).not_to have_http_status(:success)
      expect(cart.cart_items).to be_empty
    end

    it 'stops the checkout of a cart it was in, until it is removed' do
      cart.add_product(active, 1)
      gone = create(:product, name: 'Gone')
      cart.add_product(gone, 1)
      gone.archived!

      preview = api(:post, '/checkout/preview', as: customer, body: order)
      expect(preview['can_checkout']).to be(false)
      expect(preview['warnings'].sole).to include('code' => 'product_unavailable', 'blocking' => true)

      headers = auth_headers(customer).merge('Idempotency-Key' => 'a')
      post '/api/v1/checkout', params: order.to_json, headers: headers
      expect(response).to have_http_status(:unprocessable_content)
      expect(Order.count).to eq(0)

      cart.cart_items.find_by!(product: gone).destroy!
      expect(api(:post, '/checkout/preview', as: customer, body: order)['can_checkout']).to be(true)
    end

    it 'cannot be sold by hand either' do
      body = { order: { customer_name: 'Jane Doe', customer_email: 'jane@example.com', customer_phone: '0900000000' },
               order_items: [{ product_id: archived.id, quantity: 1 }] }
      api(:post, '/orders', as: admin, body: body)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['errors']).to eq(['Archived: Product is not available'])
    end

    it 'is not mentioned in a cart reminder' do
      cart.add_product(active, 1)
      expect(cart.cart_items.for_sale.count).to eq(1)
      active.archived!
      expect(cart.cart_items.for_sale.count).to eq(0)
    end

    it 'is not given away' do
      promotion = Promotion.new(promotion_type: 'free_gift', benefits: { 'gift_product_id' => archived.id })
      expect(promotion.send(:calculate_gift_items, nil)).to eq([])
    end
  end

  describe 'changing the status' do
    it 'takes an ordered product off sale, and its orders keep it' do
      item = create(:order_item, product: active)
      api(:patch, "/products/#{active.id}", as: admin, body: { product: { status: 'archived' } })

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.dig('data', 'product', 'status')).to eq('archived')
      expect(api(:get, "/orders/#{item.order_id}", as: admin)['order_items'].sole['product_id']).to eq(active.id)
    end

    it 'creates a draft, and an active product by default' do
      attributes = { name: 'New one', description: 'A long description', price: 5, stock_quantity: 1,
                     brand_id: brand.id, category_id: category.id }
      expect(api(:post, '/products', as: admin, body: { product: attributes }).dig('product', 'status')).to eq('active')
      created = api(:post, '/products', as: admin, body: { product: attributes.merge(status: 'draft') })
      expect(created.dig('product', 'status')).to eq('draft')
    end

    it 'refuses another status, and customers' do
      api(:patch, "/products/#{active.id}", as: admin, body: { product: { status: 'hidden' } })
      expect(response).to have_http_status(:unprocessable_content)
      api(:patch, "/products/#{active.id}", as: customer, body: { product: { status: 'draft' } })
      expect(response).to have_http_status(:forbidden)
      expect(active.reload).to be_active
    end
  end
end
