require 'swagger_helper'

RSpec.describe 'Brands API', type: :request do
  extend ContractSchemas

  let(:customer) { create(:user) }
  let(:admin) { create(:user, :admin) }
  let(:current_user) { customer }
  let(:Authorization) { auth_headers(current_user)['Authorization'] }

  let!(:apple) { create(:brand, name: 'Apple') }
  let!(:samsung) { create(:brand, name: 'Samsung') }

  before { create_list(:product, 2, brand: apple) }

  path '/api/v1/brands' do
    get 'List brands' do
      tags 'Brands'
      security [{ bearerAuth: [] }]
      produces 'application/json'
      parameter name: :page, in: :query, type: :integer, required: false
      parameter name: :per_page, in: :query, type: :integer, required: false

      response '200', 'brands by name, with their product counts' do
        schema envelope({ brands: { type: :array, items: ref('Brand') }, pagination: ref('Pagination') })
        run_test! do |response|
          brands = response.parsed_body.dig('data', 'brands')
          expect(brands.pluck('name', 'products_count')).to eq([['Apple', 2], ['Samsung', 0]])
        end
      end

      response '200', 'paginated' do
        let(:page) { 2 }
        let(:per_page) { 1 }

        schema envelope({ brands: { type: :array, items: ref('Brand') }, pagination: ref('Pagination') })
        run_test! do |response|
          data = response.parsed_body['data']
          expect(data['brands'].pluck('name')).to eq(['Samsung'])
          expect(data['pagination']).to include('total_count' => 2, 'has_next_page' => false, 'has_prev_page' => true)
        end
      end

      response '401', 'no token' do
        let(:Authorization) { nil }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    post 'Create a brand (admin)' do
      tags 'Brands'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      let(:body) { { brand: { name: 'Google', description: 'Pixel phones and more' } } }

      response '201', 'created' do
        let(:current_user) { admin }

        schema({ type: :object, required: %w[success data], properties: { data: ref('Brand') } })
        run_test! do
          expect(Brand.find_by(name: 'Google')).to be_present
        end
      end

      response '422', 'invalid' do
        let(:current_user) { admin }
        let(:body) { { brand: { name: 'Apple', description: 'short' } } }

        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['errors']).to be_present
        end
      end

      response '403', 'customers cannot create brands' do
        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['message']).to eq('Admin access required')
          expect(Brand.exists?(name: 'Google')).to be false
        end
      end
    end
  end

  path '/api/v1/brands/{id}' do
    parameter name: :id, in: :path, type: :integer
    let(:id) { apple.id }

    get 'Show a brand' do
      tags 'Brands'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'found' do
        schema envelope({ brand: ref('Brand'), products_count: { type: :integer } })
        run_test! do |response|
          expect(response.parsed_body['data']).to include('products_count' => 2)
        end
      end

      response '404', 'not found' do
        let(:id) { 0 }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    patch 'Update a brand (admin)' do
      tags 'Brands'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      let(:body) { { brand: { name: 'Apple Inc.', description: 'Phones, tablets and laptops' } } }

      response '200', 'updated' do
        let(:current_user) { admin }

        schema({ type: :object, required: %w[success data], properties: { data: ref('Brand') } })
        run_test! do
          expect(apple.reload.name).to eq('Apple Inc.')
        end
      end

      response '422', 'invalid' do
        let(:current_user) { admin }
        let(:body) { { brand: { name: 'Samsung', description: 'Phones, tablets and laptops' } } }

        schema ref('ErrorResponse')
        run_test! do
          expect(apple.reload.name).to eq('Apple')
        end
      end

      response '403', 'customers cannot update brands' do
        schema ref('ErrorResponse')
        run_test!
      end
    end

    delete 'Delete a brand (admin)' do
      tags 'Brands'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'deleted' do
        let(:id) { samsung.id }
        let(:current_user) { admin }

        run_test! do
          expect(Brand.exists?(samsung.id)).to be false
        end
      end

      response '403', 'customers cannot delete brands' do
        schema ref('ErrorResponse')
        run_test! do
          expect(Brand.exists?(apple.id)).to be true
        end
      end
    end
  end
end
