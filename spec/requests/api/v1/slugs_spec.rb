require 'rails_helper'

# Products, brands and categories open by id or by slug, and admins set what search engines show for them.
RSpec.describe 'Slugs and SEO fields', type: :request do
  let(:admin) { create(:user, :admin) }
  let(:customer) { create(:user) }
  let(:brand) { create(:brand, name: 'Google') }
  let(:category) { create(:category, name: 'Phones') }
  let!(:product) { create(:product, name: 'Pixel 9', brand: brand, category: category) }

  def api(verb, path, as: nil, body: nil)
    public_send(verb, "/api/v1#{path}", params: body&.to_json, headers: as ? auth_headers(as) : {})
    response.parsed_body['data']
  end

  describe 'opening by slug' do
    it 'finds a product, with the slugs of its brand and category' do
      shown = api(:get, '/products/pixel-9')['product']

      expect(shown).to include('id' => product.id, 'slug' => 'pixel-9')
      expect(shown['brand']).to eq('id' => brand.id, 'name' => 'Google', 'slug' => 'google')
      expect(shown['category']).to eq('id' => category.id, 'name' => 'Phones', 'slug' => 'phones')
    end

    it 'finds a brand and a category' do
      expect(api(:get, '/brands/google', as: customer)['brand']).to include('id' => brand.id, 'slug' => 'google')

      shown = api(:get, '/categories/phones', as: customer)
      expect(shown['category']).to include('id' => category.id, 'slug' => 'phones')
      expect(shown['products'].pluck('slug')).to eq(['pixel-9'])
    end

    it 'works for what is under a product' do
      variant = create(:product_variant, product: product)

      expect(api(:get, '/products/pixel-9/variants', as: customer).pluck('id')).to eq([variant.id])
      api(:get, '/products/pixel-9/reviews', as: customer)
      expect(response).to have_http_status(:ok)
      api(:post, '/products/pixel-9/add_to_wishlist', as: customer)
      expect(customer.product_wishlists.pluck(:product_id)).to eq([product.id])
    end

    it 'hides a draft from customers by its slug too' do
      product.update!(status: 'draft')

      ['', '/variants', '/reviews'].each do |path|
        api(:get, "/products/pixel-9#{path}", as: customer)
        expect(response).to have_http_status(:not_found)
      end
      expect(api(:get, '/products/pixel-9', as: admin)['product']['id']).to eq(product.id)
    end

    it 'answers 404 for a slug nothing has, and for an id with something after it' do
      ['/products/nothing', "/products/#{product.id}-pro", "/products/#{product.id}-pro/variants", '/brands/nothing',
       '/categories/nothing', '/products/%00'].each do |path|
        api(:get, path, as: customer)
        expect(response).to have_http_status(:not_found), path
      end
    end
  end

  describe 'setting them' do
    let(:seo) { { slug: 'chosen', meta_title: ' A title ', meta_description: 'A description' } }
    let(:saved) { { 'slug' => 'chosen', 'meta_title' => 'A title', 'meta_description' => 'A description' } }

    it 'takes them when something is created' do
      text = { name: 'New one', description: 'Long enough to be valid' }
      details = { price: 10, stock_quantity: 1, brand_id: brand.id, category_id: category.id }

      created = api(:post, '/products', as: admin, body: { product: { **text, **details, **seo } })
      expect(created['product']).to include(saved)
      expect(api(:post, '/brands', as: admin, body: { brand: { **text, **seo } })).to include(saved)
      created = api(:post, '/categories', as: admin, body: { category: { **text, **seo } })
      expect(created['category']).to include(saved)
    end

    it 'takes them alone on update, at the old slug' do
      expect(api(:patch, '/products/pixel-9', as: admin, body: { product: seo })['product']).to include(saved)
      expect(api(:patch, '/brands/google', as: admin, body: { brand: seo })).to include(saved)
      expect(api(:patch, '/categories/phones', as: admin, body: { category: seo })['category']).to include(saved)
    end

    it 'empties them with null: the slug is made from the name again' do
      product.update!(seo)

      shown = api(:patch, '/products/chosen', as: admin,
                                              body: { product: { slug: nil, meta_title: nil, meta_description: '' } })
      expect(shown['product']).to include('slug' => 'pixel-9', 'meta_title' => nil, 'meta_description' => nil)
    end

    it 'explains what is wrong' do
      create(:brand, name: 'Taken')

      { { slug: 'taken' } => 'Slug has already been taken',
        { slug: '42' } => /Slug must be lowercase letters/,
        { meta_title: 'a' * 71 } => /Meta title is too long/,
        { meta_description: 'a' * 161 } => /Meta description is too long/ }.each do |body, error|
        api(:patch, '/brands/google', as: admin, body: { brand: body })
        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body['errors']).to contain_exactly(error)
      end
    end

    it 'is for admins' do
      api(:patch, '/products/pixel-9', as: customer, body: { product: seo })

      expect(response).to have_http_status(:forbidden)
    end
  end
end
