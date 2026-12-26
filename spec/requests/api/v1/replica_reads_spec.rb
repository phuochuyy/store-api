require 'rails_helper'

# Which requests may read from the replica. It is a moment behind, so what a customer just did is never read there.
RSpec.describe 'Reading from the replica', type: :request do
  let(:customer) { create(:user) }
  let(:admin) { create(:user, :admin) }
  let(:product) { create(:product) }

  def reads_there?(path, as: nil)
    used = false
    allow(Database::ReadReplica).to receive(:read).and_wrap_original do |read, &action|
      used = true
      read.call(&action)
    end
    get "/api/v1#{path}", headers: as ? auth_headers(as) : {}
    expect(response).to have_http_status(:ok), "#{path}: #{response.body}"
    used
  end

  it 'sends the catalog there' do
    ["/products?search=#{product.name}", '/products/search?facets=true', '/products/suggestions?search=nothing',
     "/products/#{product.slug}", "/products/#{product.id}/variants", '/brands', "/brands/#{product.brand_id}",
     '/categories', '/categories/tree', "/categories/#{product.category_id}"].each do |path|
      expect(reads_there?(path, as: customer)).to be(true), path
    end
  end

  it 'lets admins see what they just saved, but takes their statistics from there' do
    ['/products', "/products/#{product.id}", '/brands', '/categories/tree'].each do |path|
      expect(reads_there?(path, as: admin)).to be(false), path
    end
    %w[dashboard inventory sales].each do |report|
      expect(reads_there?("/statistics/#{report}", as: admin)).to be true
    end
  end

  it "reads a customer's own things from the primary" do
    %w[/carts /orders /notifications /users/addresses /products/reviews /products/wishlists].each do |path|
      expect(reads_there?(path, as: customer)).to be(false), path
    end
  end

  it 'checks the token before it turns to the replica' do
    checked_on = nil
    allow(Auth::TokenValidationService).to receive(:authenticate).and_wrap_original do |check, token|
      checked_on = ActiveRecord::Base.connected_to?(role: :writing) && !ActiveRecord::Base.current_preventing_writes
      check.call(token)
    end

    expect(reads_there?('/brands', as: customer)).to be true
    expect(checked_on).to be true
  end
end
