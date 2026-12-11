require 'rails_helper'

# Wishlist items, comparisons and addresses belong to one user. Another user gets 404 on every
# action, so neither the record nor its existence leaks (KI-038).
RSpec.describe 'Records only their owner reaches', type: :request do
  let(:owner) { create(:user) }
  let(:stranger) { create(:user) }
  let(:product) { create(:product) }

  def call(verb, path, user, params = nil)
    public_send(verb, path, params: params, headers: auth_headers(user), as: :json)
  end

  describe 'wishlist items' do
    let!(:wishlist) { ProductWishlist.create!(user: owner, product: product) }
    let(:path) { "/api/v1/products/wishlists/#{wishlist.id}" }

    it 'answers 404 to another user' do
      call(:get, path, stranger)
      expect(response).to have_http_status(:not_found)
      expect(response.body).not_to include(product.name)

      call(:delete, path, stranger)
      expect(response).to have_http_status(:not_found)
      expect(ProductWishlist.exists?(wishlist.id)).to be true
    end

    it 'lets the owner read and remove the item' do
      call(:get, path, owner)
      expect(response).to have_http_status(:ok)

      call(:delete, path, owner)
      expect(response).to have_http_status(:ok)
      expect(ProductWishlist.exists?(wishlist.id)).to be false
    end
  end

  describe 'product comparisons' do
    let(:other_product) { create(:product) }
    let!(:comparison) do
      owner.product_comparisons.build.tap do |c|
        c.product_ids_array = [product.id, other_product.id]
        c.save!
      end
    end
    let(:path) { "/api/v1/products/comparisons/#{comparison.id}" }

    it 'answers 404 to another user' do
      call(:get, path, stranger)
      expect(response).to have_http_status(:not_found)
      expect(response.body).not_to include(product.name)

      call(:patch, path, stranger, { product_ids: [product.id, create(:product).id] })
      expect(response).to have_http_status(:not_found)

      call(:delete, path, stranger)
      expect(response).to have_http_status(:not_found)
      expect(comparison.reload.product_ids_array).to eq([product.id, other_product.id])
    end

    it 'lets the owner read and delete the comparison' do
      call(:get, path, owner)
      expect(response).to have_http_status(:ok)

      call(:delete, path, owner)
      expect(response).to have_http_status(:ok)
      expect(ProductComparison.exists?(comparison.id)).to be false
    end
  end

  describe 'addresses' do
    let!(:address) do
      UserAddress.create!(user: owner, full_name: 'Jane Owner', address_line1: '1 Private Rd', city: 'Austin',
                          postal_code: '73301', country: 'US', phone: '+15125550100', address_type: 'shipping')
    end
    let(:path) { "/api/v1/users/addresses/#{address.id}" }

    it 'answers 404 to another user and never shows the address' do
      call(:get, path, stranger)
      expect(response).to have_http_status(:not_found)
      expect(response.body).not_to include('1 Private Rd')

      call(:patch, path, stranger, { address: { city: 'Dallas' } })
      expect(response).to have_http_status(:not_found)

      call(:post, "#{path}/set_default", stranger)
      expect(response).to have_http_status(:not_found)

      call(:delete, path, stranger)
      expect(response).to have_http_status(:not_found)
      expect(address.reload.city).to eq('Austin')
    end

    it 'lets the owner read, update and delete the address' do
      call(:get, path, owner)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('1 Private Rd')

      call(:patch, path, owner, { address: { city: 'Dallas' } })
      expect(response).to have_http_status(:ok)
      expect(address.reload.city).to eq('Dallas')

      call(:delete, path, owner)
      expect(response).to have_http_status(:ok)
      expect(UserAddress.exists?(address.id)).to be false
    end
  end

  describe 'the owner’s own flows' do
    it 'creates a comparison and replaces its products, keeping the ones still compared' do
      first, second, third = create_list(:product, 3)

      call(:post, '/api/v1/products/comparisons', owner, { product_ids: [first.id, second.id] })
      expect(response).to have_http_status(:created)
      comparison = owner.product_comparisons.sole
      expect(comparison.product_ids_array).to eq([first.id, second.id])

      call(:patch, "/api/v1/products/comparisons/#{comparison.id}", owner, { product_ids: [second.id, third.id] })
      expect(response).to have_http_status(:ok)
      expect(comparison.reload.product_ids_array).to eq([second.id, third.id])
      expect(response.parsed_body.dig('data', 'comparison', 'products').pluck('id')).to eq([second.id, third.id])
    end

    it 'updates one field of an address and keeps the rest, its type included' do
      address = UserAddress.create!(user: owner, full_name: 'Jane Owner', address_line1: '1 Private Rd',
                                    city: 'Austin', postal_code: '73301', country: 'US', address_type: 'billing')

      call(:patch, "/api/v1/users/addresses/#{address.id}", owner, { address: { city: 'Dallas' } })

      expect(response).to have_http_status(:ok)
      expect(address.reload).to have_attributes(city: 'Dallas', address_type: 'billing', full_name: 'Jane Owner')
    end

    it 'refuses an update that blanks a required field' do
      address = UserAddress.create!(user: owner, full_name: 'Jane Owner', address_line1: '1 Private Rd',
                                    city: 'Austin', postal_code: '73301', country: 'US', address_type: 'shipping')

      call(:patch, "/api/v1/users/addresses/#{address.id}", owner, { address: { city: '' } })

      expect(response).to have_http_status(:unprocessable_content)
      expect(address.reload.city).to eq('Austin')
    end
  end
end
