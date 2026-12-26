require 'rails_helper'

# KI-060: people look around before they sign in.
RSpec.describe 'The catalog for guests', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:product) { create(:product) }
  let(:draft) { create(:product, status: 'draft') }

  def status_of(path, headers: {})
    get "/api/v1#{path}", headers: headers
    response.status
  end

  it 'shows brands, categories, variants and reviews' do
    variant = create(:product_variant, product: product)
    review = create(:product_review, product: product)

    paths = ['/brands', "/brands/#{product.brand.slug}", '/categories', '/categories/tree',
             "/categories/#{product.category.slug}", "/products/#{product.slug}/variants",
             "/products/#{product.id}/variants/#{variant.id}", '/products/reviews',
             "/products/#{product.id}/reviews", "/products/reviews/#{review.id}"]
    expect(paths.index_with { |path| status_of(path) }).to eq(paths.index_with { 200 })
  end

  it 'hides what is not public, as if it did not exist' do
    retired = create(:product_variant, product: product, is_active: false)
    pending = create(:product_review, :pending, product: product)
    hidden = ["/products/#{product.id}/variants/#{retired.id}", "/products/reviews/#{pending.id}",
              "/products/#{draft.id}/variants", "/products/#{draft.id}/reviews"]

    expect(hidden.index_with { |path| status_of(path) }).to eq(hidden.index_with { 404 })
    get '/api/v1/products/reviews', params: { status: 'pending' }
    expect(response.parsed_body.dig('data', 'reviews')).to be_empty
    # Admins still reach all of it through the same endpoints.
    expect(hidden.map { |path| status_of(path, headers: auth_headers(admin)) }).to all(eq(200))
  end

  it 'leaves out drafts from the products of a category' do
    draft.update!(category: product.category)
    get "/api/v1/categories/#{product.category.id}"

    expect(response.parsed_body.dig('data', 'products').pluck('id')).to eq([product.id])
  end

  it 'treats an expired session as a guest' do
    expect(status_of('/brands', headers: { 'Authorization' => 'Bearer expired' })).to eq(200)
  end

  # A new endpoint asks for a token unless it is added here on purpose.
  it 'is all that the API answers without a token' do
    open_to_guests = %w[
      health#index auth#login auth#register auth#refresh_token auth#verify_email auth#resend_verification
      auth#password_reset auth#password_reset_confirm orders/orders#track payments/webhooks#create
      products/products#index products/products#show products/products#search products/suggestions#index
      products/variants#index products/variants#show products/reviews#index products/reviews#show
      brands#index brands#show categories#index categories#show categories#tree
    ]
    routes = Rails.application.routes.routes.select { |route| route.defaults[:controller]&.start_with?('api/v1/') }
    answered = routes.reject do |route|
      path = route.path.spec.to_s.sub('(.:format)', '').gsub(/:\w+/, '1')
      process(route.verb.downcase, path)
      response.status == 401 && response.parsed_body['message'] == 'Token missing'
    end

    actions = answered.map { |route| route.defaults.values_at(:controller, :action).join('#').delete_prefix('api/v1/') }
    expect(actions.uniq).to match_array(open_to_guests)
  end
end
