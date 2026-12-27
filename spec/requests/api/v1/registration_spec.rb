require 'rails_helper'

RSpec.describe 'Registration', type: :request do
  let(:fields) do
    { name: 'Bob Stone', first_name: 'Bob', last_name: 'Stone', email: 'bob@example.com',
      password: 'Secret123!', password_confirmation: 'Secret123!' }
  end

  def register(body, headers: {})
    post '/api/v1/auth/register', params: body, headers: headers, as: :json
  end

  # KI-056
  context 'with the fields inside a user object' do
    it 'creates the account' do
      register({ user: fields })

      expect(response).to have_http_status(:created)
      expect(User.find_by(email: 'bob@example.com')).to have_attributes(first_name: 'Bob', role: 'customer')
    end

    it 'takes them from a form too' do
      post '/api/v1/auth/register', params: { user: fields }

      expect(response).to have_http_status(:created)
    end

    it 'does not let anybody become an admin' do
      register({ user: fields.merge(role: 'admin') })

      expect(User.find_by(email: 'bob@example.com')).to be_customer
    end

    it 'lets an admin choose the role' do
      register({ user: fields.merge(role: 'admin') }, headers: auth_headers(create(:user, :admin)))

      expect(User.find_by(email: 'bob@example.com')).to be_admin
    end

    it 'says what is wrong with them' do
      register({ user: fields.merge(password_confirmation: 'Another1!') })

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['errors'].to_s).to include('Password confirmation')
    end

    it 'refuses a user that is not an object' do
      ['bob', ['bob'], [fields]].each do |user|
        expect { register({ user: }) }.not_to change(User, :count)
        expect(response).to have_http_status(:bad_request)
      end
    end
  end
end
