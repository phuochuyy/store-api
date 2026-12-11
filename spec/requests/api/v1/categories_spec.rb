require 'swagger_helper'

RSpec.describe 'Categories API', type: :request do
  extend ContractSchemas

  let(:customer) { create(:user) }
  let(:admin) { create(:user, :admin) }
  let(:current_user) { customer }
  let(:Authorization) { auth_headers(current_user)['Authorization'] }

  let!(:phones) { create(:category, name: 'Phones') }
  let!(:tablets) { create(:category, name: 'Tablets') }

  before { create_list(:product, 3, category: phones) }

  path '/api/v1/categories' do
    get 'List categories' do
      tags 'Categories'
      security [{ bearerAuth: [] }]
      produces 'application/json'
      parameter name: :page, in: :query, type: :integer, required: false
      parameter name: :per_page, in: :query, type: :integer, required: false

      response '200', 'categories by name, with their product counts' do
        schema envelope({ categories: { type: :array, items: ref('Category') }, pagination: ref('Pagination') })
        run_test! do |response|
          categories = response.parsed_body.dig('data', 'categories')
          expect(categories.pluck('name', 'products_count')).to eq([['Phones', 3], ['Tablets', 0]])
        end
      end

      response '401', 'no token' do
        let(:Authorization) { nil }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    post 'Create a category (admin)' do
      tags 'Categories'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      let(:body) { { category: { name: 'Laptops', description: 'Portable computers' } } }

      response '201', 'created' do
        let(:current_user) { admin }

        schema envelope({ category: ref('Category') })
        run_test! do
          expect(Category.find_by(name: 'Laptops')).to be_present
        end
      end

      response '422', 'invalid' do
        let(:current_user) { admin }
        let(:body) { { category: { name: 'Phones', description: 'short' } } }

        schema ref('ErrorResponse')
        run_test!
      end

      response '403', 'customers cannot create categories' do
        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['message']).to eq('Admin access required')
        end
      end
    end
  end

  path '/api/v1/categories/{id}' do
    parameter name: :id, in: :path, type: :integer
    let(:id) { phones.id }

    get 'Show a category and its first products' do
      tags 'Categories'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'found' do
        schema envelope({ category: ref('Category'),
                          products: { type: :array, items: { type: :object, required: %w[id name price] } } })
        run_test! do |response|
          data = response.parsed_body['data']
          expect(data.dig('category', 'products_count')).to eq(3)
          expect(data['products'].size).to eq(3)
        end
      end

      response '404', 'not found' do
        let(:id) { 0 }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    patch 'Update a category (admin)' do
      tags 'Categories'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      let(:body) { { category: { name: 'Smartphones', description: 'Phones that do everything' } } }

      response '200', 'updated' do
        let(:current_user) { admin }

        schema envelope({ category: ref('Category') })
        run_test! do
          expect(phones.reload.name).to eq('Smartphones')
        end
      end

      response '422', 'invalid' do
        let(:current_user) { admin }
        let(:body) { { category: { name: 'Tablets', description: 'Phones that do everything' } } }

        schema ref('ErrorResponse')
        run_test! do
          expect(phones.reload.name).to eq('Phones')
        end
      end

      response '403', 'customers cannot update categories' do
        schema ref('ErrorResponse')
        run_test!
      end
    end

    delete 'Delete a category (admin)' do
      tags 'Categories'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'deleted' do
        let(:id) { tablets.id }
        let(:current_user) { admin }

        run_test! do
          expect(Category.exists?(tablets.id)).to be false
        end
      end

      response '403', 'customers cannot delete categories' do
        schema ref('ErrorResponse')
        run_test! do
          expect(Category.exists?(phones.id)).to be true
        end
      end
    end
  end
end
