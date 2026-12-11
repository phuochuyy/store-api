require 'swagger_helper'

RSpec.describe 'Wishlists and comparisons API', type: :request do
  extend ContractSchemas

  let(:customer) { create(:user) }
  let(:other) { create(:user) }
  let(:Authorization) { auth_headers(customer)['Authorization'] }

  let(:phone) { create(:product, name: 'Phone') }
  let(:tablet) { create(:product, name: 'Tablet') }
  let(:laptop) { create(:product, name: 'Laptop') }

  def compare(user, products)
    user.product_comparisons.build.tap { |c| c.product_ids_array = products.map(&:id) }.tap(&:save!)
  end

  describe 'wishlists' do
    let!(:mine) { customer.product_wishlists.create!(product: phone) }
    let!(:theirs) { other.product_wishlists.create!(product: tablet) }

    path '/api/v1/products/wishlists' do
      get 'List my wishlist' do
        tags 'Wishlists'
        security [{ bearerAuth: [] }]
        produces 'application/json'

        response '200', 'my items only' do
          schema envelope({ wishlists: { type: :array, items: ref('ProductWishlist') }, pagination: ref('Pagination') })
          run_test! do |response|
            expect(response.parsed_body.dig('data', 'wishlists').map { |w| w.dig('product', 'name') }).to eq(['Phone'])
          end
        end

        response '401', 'no token' do
          let(:Authorization) { nil }

          schema ref('ErrorResponse')
          run_test!
        end
      end

      post 'Add a product to my wishlist' do
        tags 'Wishlists'
        security [{ bearerAuth: [] }]
        consumes 'application/json'
        produces 'application/json'
        parameter name: :body, in: :body, schema: { type: :object }

        let(:body) { { product_id: laptop.id } }

        response '201', 'added' do
          schema envelope({ wishlist: ref('ProductWishlist') })
          run_test! do
            expect(customer.product_wishlists.pluck(:product_id)).to contain_exactly(phone.id, laptop.id)
          end
        end

        response '422', 'already in the wishlist' do
          let(:body) { { product_id: phone.id } }

          schema ref('ErrorResponse')
          run_test!
        end

        response '404', 'unknown product' do
          let(:body) { { product_id: 0 } }

          schema ref('ErrorResponse')
          run_test!
        end
      end
    end

    path '/api/v1/products/wishlists/my_wishlist' do
      get 'My wishlist with its total' do
        tags 'Wishlists'
        security [{ bearerAuth: [] }]
        produces 'application/json'

        response '200', 'with total_count' do
          schema envelope({ wishlists: { type: :array, items: ref('ProductWishlist') },
                            total_count: { type: :integer } })
          run_test! do |response|
            expect(response.parsed_body.dig('data', 'total_count')).to eq(1)
          end
        end
      end
    end

    path '/api/v1/products/wishlists/{id}' do
      parameter name: :id, in: :path, type: :integer
      let(:id) { mine.id }

      get 'Get one of my wishlist items' do
        tags 'Wishlists'
        security [{ bearerAuth: [] }]
        produces 'application/json'

        response '200', 'found' do
          schema envelope({ wishlist: ref('ProductWishlist') })
          run_test!
        end

        response '404', "another user's item" do
          let(:id) { theirs.id }

          schema ref('ErrorResponse')
          run_test!
        end
      end

      delete 'Remove one of my wishlist items' do
        tags 'Wishlists'
        security [{ bearerAuth: [] }]
        produces 'application/json'

        response '200', 'removed' do
          run_test! do
            expect(ProductWishlist.exists?(mine.id)).to be false
          end
        end

        response '404', "another user's item" do
          let(:id) { theirs.id }

          schema ref('ErrorResponse')
          run_test! do
            expect(ProductWishlist.exists?(theirs.id)).to be true
          end
        end
      end
    end
  end

  describe 'comparisons' do
    let!(:mine) { compare(customer, [tablet, phone]) }
    let!(:theirs) { compare(other, [phone, laptop]) }

    path '/api/v1/products/comparisons' do
      get 'List my comparisons' do
        tags 'Product Comparisons'
        security [{ bearerAuth: [] }]
        produces 'application/json'

        response '200', 'mine, products in the order chosen' do
          schema envelope({ comparisons: { type: :array, items: ref('ProductComparison') },
                            pagination: ref('Pagination') })
          run_test! do |response|
            comparisons = response.parsed_body.dig('data', 'comparisons')
            expect(comparisons.map { |c| c['products'].pluck('name') }).to eq([%w[Tablet Phone]])
          end
        end
      end

      post 'Compare products' do
        tags 'Product Comparisons'
        security [{ bearerAuth: [] }]
        consumes 'application/json'
        produces 'application/json'
        parameter name: :body, in: :body, schema: { type: :object }

        let(:body) { { product_ids: [laptop.id, phone.id, tablet.id] } }

        response '201', 'created' do
          schema envelope({ comparison: ref('ProductComparison') })
          run_test! do |response|
            names = response.parsed_body.dig('data', 'comparison', 'products').pluck('name')
            expect(names).to eq(%w[Laptop Phone Tablet])
          end
        end

        response '400', 'only one product' do
          let(:body) { { product_ids: [phone.id] } }

          schema ref('ErrorResponse')
          run_test!
        end

        response '404', 'an unknown product' do
          let(:body) { { product_ids: [phone.id, 0] } }

          schema ref('ErrorResponse')
          run_test!
        end
      end
    end

    path '/api/v1/products/comparisons/my_comparisons' do
      get 'All my comparisons with their total' do
        tags 'Product Comparisons'
        security [{ bearerAuth: [] }]
        produces 'application/json'

        response '200', 'with total_count' do
          schema envelope({ comparisons: { type: :array, items: ref('ProductComparison') },
                            total_count: { type: :integer } })
          run_test! do |response|
            expect(response.parsed_body.dig('data', 'total_count')).to eq(1)
          end
        end
      end
    end

    path '/api/v1/products/comparisons/{id}' do
      parameter name: :id, in: :path, type: :integer
      let(:id) { mine.id }

      get 'Get one of my comparisons' do
        tags 'Product Comparisons'
        security [{ bearerAuth: [] }]
        produces 'application/json'

        response '200', 'found' do
          schema envelope({ comparison: ref('ProductComparison') })
          run_test!
        end

        response '404', "another user's comparison" do
          let(:id) { theirs.id }

          schema ref('ErrorResponse')
          run_test!
        end
      end

      patch 'Replace the compared products' do
        tags 'Product Comparisons'
        security [{ bearerAuth: [] }]
        consumes 'application/json'
        produces 'application/json'
        parameter name: :body, in: :body, schema: { type: :object }

        let(:body) { { product_ids: [phone.id, laptop.id] } }

        response '200', 'replaced' do
          schema envelope({ comparison: ref('ProductComparison') })
          run_test! do
            expect(mine.reload.product_ids_array).to eq([phone.id, laptop.id])
          end
        end

        response '400', 'more than five products' do
          let(:body) { { product_ids: create_list(:product, 6).map(&:id) } }

          schema ref('ErrorResponse')
          run_test! do
            expect(mine.reload.product_ids_array).to eq([tablet.id, phone.id])
          end
        end

        response '404', "another user's comparison" do
          let(:id) { theirs.id }

          schema ref('ErrorResponse')
          run_test!
        end
      end

      delete 'Delete one of my comparisons' do
        tags 'Product Comparisons'
        security [{ bearerAuth: [] }]
        produces 'application/json'

        response '200', 'deleted' do
          run_test! do
            expect(ProductComparison.exists?(mine.id)).to be false
          end
        end

        response '404', "another user's comparison" do
          let(:id) { theirs.id }

          schema ref('ErrorResponse')
          run_test! do
            expect(ProductComparison.exists?(theirs.id)).to be true
          end
        end
      end
    end
  end
end
