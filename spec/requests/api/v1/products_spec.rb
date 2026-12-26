require 'swagger_helper'

RSpec.describe 'Products API', type: :request do
  extend ContractSchemas

  let(:admin) { create(:user, :admin) }
  let(:customer) { create(:user) }
  let(:current_user) { admin }
  let(:Authorization) { auth_headers(current_user)['Authorization'] }

  let(:apple) { create(:brand, name: 'Apple') }
  let(:phones) { create(:category, name: 'Phones') }
  let!(:iphone) { create(:product, name: 'iPhone', price: 999, brand: apple, category: phones) }
  let!(:case_product) { create(:product, name: 'Phone case', price: 19, category: phones, stock_quantity: 0) }

  path '/api/v1/products' do
    get 'List products' do
      tags 'Products'
      produces 'application/json'
      parameter name: :brand_id, in: :query, type: :integer, required: false
      parameter name: :min_price, in: :query, type: :number, required: false
      parameter name: :in_stock, in: :query, type: :boolean, required: false

      list = envelope({ products: { type: :array, items: ref('Product') }, pagination: ref('Pagination') })

      response '200', 'public, no token needed' do
        schema(list)
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'products').size).to eq(2)
        end
      end

      response '200', 'filtered by brand' do
        let(:brand_id) { apple.id }

        schema(list)
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'products').pluck('name')).to eq(['iPhone'])
        end
      end

      response '200', 'in stock above a price' do
        let(:min_price) { 10 }
        let(:in_stock) { true }

        schema(list)
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'products').pluck('name')).to eq(['iPhone'])
        end
      end
    end

    post 'Create product (admin)' do
      tags 'Products'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: ref('ProductRequest')

      let(:body) do
        { product: { name: 'iPad', description: 'A tablet for everything', price: 599, stock_quantity: 5,
                     brand_id: apple.id, category_id: phones.id, specifications: '{"storage":"128GB"}' } }
      end

      response '201', 'created' do
        schema envelope({ product: ref('Product') })
        run_test! do |response|
          product = response.parsed_body.dig('data', 'product')
          expect(product).to include('name' => 'iPad', 'specifications' => { 'storage' => '128GB' })
          expect(response.parsed_body['data']).not_to have_key('success')
        end
      end

      response '422', 'unknown brand' do
        let(:body) do
          { product: { name: 'iPad', description: 'A tablet for everything', price: 599, stock_quantity: 5,
                       brand_id: 0, category_id: phones.id } }
        end

        schema ref('ErrorResponse')
        run_test!
      end

      response '403', 'customers cannot create products' do
        let(:current_user) { customer }

        schema ref('ErrorResponse')
        run_test! do
          expect(Product.exists?(name: 'iPad')).to be false
        end
      end

      response '401', 'no token' do
        let(:Authorization) { nil }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/products/search' do
    get 'Search products' do
      tags 'Products'
      produces 'application/json'
      parameter name: :search, in: :query, type: :string, required: false

      let(:search) { 'case' }

      response '200', 'matches by name' do
        schema envelope({ products: { type: :array, items: ref('Product') }, pagination: ref('Pagination') })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'products').pluck('name')).to eq(['Phone case'])
        end
      end

      response '200', 'with facets, for several brands' do
        parameter name: :facets, in: :query, type: :boolean, required: false
        parameter name: :brand_id, in: :query, type: :string, required: false
        let(:search) { nil }
        let(:facets) { true }
        let(:brand_id) { Product.pluck(:brand_id).join(',') }

        schema envelope({ products: { type: :array, items: ref('Product') }, pagination: ref('Pagination'),
                          facets: ref('ProductFacets') })
        run_test! do |response|
          data = response.parsed_body['data']
          expect(data['facets']['brands'].sum { |brand| brand['count'] }).to eq(data['products'].size)
          expect(data['facets']['price']['ranges'].first).to include('min_price' => '0.0', 'max_price' => '99.99')
        end
      end
    end
  end

  path '/api/v1/products/{id}' do
    parameter name: :id, in: :path, type: :integer
    let(:id) { iphone.id }

    get 'Get product' do
      tags 'Products'
      produces 'application/json'

      response '200', 'with related products of the same category' do
        schema envelope({ product: ref('Product'), related_products: { type: :array, items: ref('Product') } })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'related_products').pluck('name')).to eq(['Phone case'])
        end
      end

      response '404', 'not found' do
        let(:id) { 0 }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    patch 'Update product (admin)' do
      tags 'Products'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: ref('ProductRequest')

      let(:body) { { product: { price: 899 } } }

      response '200', 'only the fields sent change' do
        schema envelope({ product: ref('Product') })
        run_test! do
          expect(iphone.reload).to have_attributes(price: 899, name: 'iPhone', brand_id: apple.id)
        end
      end

      response '409', 'the stock is no longer what the administrator saw' do
        let(:body) { { product: { stock_quantity: 50, stock_quantity_was: iphone.stock_quantity + 1 } } }

        schema ref('ErrorResponse')
        run_test!
      end

      response '422', 'checked together with the current values' do
        let(:body) { { product: { price: 0 } } }

        schema ref('ErrorResponse')
        run_test! do
          expect(iphone.reload.price).to eq(999)
        end
      end

      response '403', 'customers cannot update products' do
        let(:current_user) { customer }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    delete 'Delete product (admin)' do
      tags 'Products'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'deleted' do
        let(:id) { case_product.id }

        run_test! do
          expect(Product.exists?(case_product.id)).to be false
        end
      end

      response '422', 'a product that was ordered stays' do
        before { create(:order_item, product: iphone) }

        schema ref('ErrorResponse')
        run_test! do
          expect(Product.exists?(iphone.id)).to be true
        end
      end

      response '403', 'customers cannot delete products' do
        let(:current_user) { customer }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/products/{id}/upload_image' do
    parameter name: :id, in: :path, type: :integer
    let(:id) { iphone.id }

    post 'Upload product image (admin)' do
      tags 'Products'
      security [{ bearerAuth: [] }]
      consumes 'multipart/form-data'
      produces 'application/json'
      parameter name: :image, in: :formData, type: :file, required: false

      let(:image) { Rack::Test::UploadedFile.new(file_fixture('test.jpg'), 'image/jpeg') }

      response '200', 'uploaded' do
        run_test! do
          expect(iphone.reload.image).to be_attached
        end
      end

      response '422', 'no image file' do
        let(:image) { nil }

        schema ref('ErrorResponse')
        run_test! do
          expect(iphone.reload.image).not_to be_attached
        end
      end

      response '422', 'the product already has an image' do
        before do
          iphone.image.attach(io: file_fixture('test.jpg').open, filename: 'old.jpg', content_type: 'image/jpeg')
        end

        schema ref('ErrorResponse')
        run_test!
      end

      response '403', 'customers cannot upload images' do
        let(:current_user) { customer }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/products/{id}/remove_image' do
    parameter name: :id, in: :path, type: :integer
    let(:id) { iphone.id }

    delete 'Remove product image (admin)' do
      tags 'Products'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'removed' do
        before do
          iphone.image.attach(io: file_fixture('test.jpg').open, filename: 'old.jpg', content_type: 'image/jpeg')
        end

        run_test! do
          expect(iphone.reload.image).not_to be_attached
        end
      end

      response '422', 'no image to remove' do
        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/products/{id}/add_to_wishlist' do
    parameter name: :id, in: :path, type: :integer
    let(:id) { iphone.id }
    let(:current_user) { customer }

    post 'Add product to my wishlist' do
      tags 'Wishlists'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'added' do
        schema envelope({ wishlist: { type: :object, required: %w[id product_id] } })
        run_test! do
          expect(customer.product_wishlists.pluck(:product_id)).to eq([iphone.id])
        end
      end

      response '422', 'already in the wishlist' do
        before { customer.product_wishlists.create!(product: iphone) }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/products/{id}/remove_from_wishlist' do
    parameter name: :id, in: :path, type: :integer
    let(:id) { iphone.id }
    let(:current_user) { customer }

    delete 'Remove product from my wishlist' do
      tags 'Wishlists'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'removed' do
        before { customer.product_wishlists.create!(product: iphone) }

        run_test! do
          expect(ProductWishlist.where(user: customer)).to be_empty
        end
      end

      response '404', 'not in the wishlist' do
        schema ref('ErrorResponse')
        run_test!
      end
    end
  end
end
