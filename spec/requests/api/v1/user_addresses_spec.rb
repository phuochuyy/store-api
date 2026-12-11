require 'swagger_helper'

RSpec.describe 'User addresses API', type: :request do
  extend ContractSchemas

  let(:customer) { create(:user) }
  let(:other) { create(:user) }
  let(:Authorization) { auth_headers(customer)['Authorization'] }

  def address(user, **attrs)
    UserAddress.create!(user: user, full_name: 'Ann Lee', address_line1: '1 Main St', city: 'Austin',
                        postal_code: '73301', country: 'US', address_type: 'shipping', **attrs)
  end

  let!(:home) { address(customer, is_default: true) }
  let!(:office) { address(customer, address_line1: '9 Office Park') }
  let!(:billing) { address(customer, address_type: 'billing') }
  let!(:theirs) { address(other) }

  path '/api/v1/users/addresses' do
    get 'List my addresses' do
      tags 'User Addresses'
      security [{ bearerAuth: [] }]
      produces 'application/json'
      parameter name: :address_type, in: :query, type: :string, required: false

      list = envelope({ addresses: { type: :array, items: ref('UserAddress') }, total_count: { type: :integer } })

      response '200', 'mine only' do
        schema(list)
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'addresses').pluck('id')).to contain_exactly(home.id, office.id,
                                                                                               billing.id)
        end
      end

      response '200', 'by type' do
        let(:address_type) { 'billing' }

        schema(list)
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'addresses').pluck('id')).to eq([billing.id])
        end
      end

      response '401', 'no token' do
        let(:Authorization) { nil }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    post 'Add an address' do
      tags 'User Addresses'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: ref('UserAddressRequest')

      let(:body) do
        { address: { full_name: 'Ann Lee', address_line1: '5 New Rd', city: 'Dallas', postal_code: '75001',
                     country: 'US', is_default: true } }
      end

      response '201', 'a new default replaces the old one' do
        schema envelope({ address: ref('UserAddress') })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'address')).to include('address_type' => 'shipping',
                                                                         'is_default' => true)
          expect(home.reload.is_default).to be false
        end
      end

      response '422', 'missing fields' do
        let(:body) { { address: { full_name: 'Ann Lee' } } }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/users/addresses/default' do
    get 'Get my default address' do
      tags 'User Addresses'
      security [{ bearerAuth: [] }]
      produces 'application/json'
      parameter name: :address_type, in: :query, type: :string, required: false

      response '200', 'the default shipping address' do
        schema envelope({ address: ref('UserAddress') })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'address', 'id')).to eq(home.id)
        end
      end

      response '404', 'no default of that type' do
        let(:address_type) { 'billing' }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/users/addresses/{id}' do
    parameter name: :id, in: :path, type: :integer
    let(:id) { office.id }

    get 'Get one of my addresses' do
      tags 'User Addresses'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'found' do
        schema envelope({ address: ref('UserAddress') })
        run_test!
      end

      response '404', "another user's address" do
        let(:id) { theirs.id }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    patch 'Update one of my addresses' do
      tags 'User Addresses'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: ref('UserAddressRequest')

      let(:body) { { address: { city: 'Houston' } } }

      response '200', 'only the fields sent change' do
        schema envelope({ address: ref('UserAddress') })
        run_test! do
          expect(office.reload).to have_attributes(city: 'Houston', address_line1: '9 Office Park',
                                                   address_type: 'shipping')
        end
      end

      response '422', 'invalid type' do
        let(:body) { { address: { address_type: 'pickup' } } }

        schema ref('ErrorResponse')
        run_test! do
          expect(office.reload.address_type).to eq('shipping')
        end
      end

      response '404', "another user's address" do
        let(:id) { theirs.id }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    delete 'Delete one of my addresses' do
      tags 'User Addresses'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'deleted' do
        run_test! do
          expect(UserAddress.exists?(office.id)).to be false
        end
      end

      response '404', "another user's address" do
        let(:id) { theirs.id }

        schema ref('ErrorResponse')
        run_test! do
          expect(UserAddress.exists?(theirs.id)).to be true
        end
      end
    end
  end

  path '/api/v1/users/addresses/{id}/set_default' do
    parameter name: :id, in: :path, type: :integer
    let(:id) { office.id }

    post 'Make an address my default' do
      tags 'User Addresses'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'the previous default of the type is cleared' do
        schema envelope({ address: ref('UserAddress') })
        run_test! do
          expect(office.reload.is_default).to be true
          expect(home.reload.is_default).to be false
          expect(billing.reload.is_default).to be false
        end
      end

      response '404', "another user's address" do
        let(:id) { theirs.id }

        schema ref('ErrorResponse')
        run_test! do
          expect(theirs.reload.is_default).to be false
        end
      end
    end
  end
end
