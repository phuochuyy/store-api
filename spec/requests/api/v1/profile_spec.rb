require 'swagger_helper'

RSpec.describe 'User profile API', type: :request do
  extend ContractSchemas

  let(:user) { create(:user, first_name: 'Ann', last_name: 'Lee', phone: '+1 555 0100') }
  let(:Authorization) { auth_headers(user)['Authorization'] }

  def attach_avatar
    user.avatar.attach(io: file_fixture('test.jpg').open, filename: 'me.jpg', content_type: 'image/jpeg')
  end

  path '/api/v1/users/profile' do
    get 'Get my profile' do
      tags 'User Profile'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'my profile' do
        before do
          UserAddress.create!(user: user, full_name: 'Ann Lee', address_line1: '1 Main St', city: 'Austin',
                              postal_code: '73301', country: 'US', address_type: 'shipping')
        end

        schema envelope({ profile: ref('UserProfile') })
        run_test! do |response|
          profile = response.parsed_body.dig('data', 'profile')
          expect(profile).to include('first_name' => 'Ann', 'avatar_url' => nil)
          expect(profile['addresses'].size).to eq(1)
        end
      end

      response '401', 'no token' do
        let(:Authorization) { nil }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    patch 'Update my profile' do
      tags 'User Profile'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      let(:body) { { profile: { first_name: 'Annie', date_of_birth: '1990-04-01', bio: 'Hi' } } }

      response '200', 'only the fields sent change' do
        schema envelope({ profile: ref('UserProfile') })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'profile')).to include('first_name' => 'Annie',
                                                                         'date_of_birth' => '1990-04-01')
          expect(user.reload).to have_attributes(first_name: 'Annie', last_name: 'Lee', phone: '+1 555 0100', bio: 'Hi')
        end
      end

      response '200', 'emails turned on, then off' do
        let(:body) { { profile: { email_notifications_enabled: true } } }

        before { user.update!(preferences: { 'theme' => 'dark', 'notifications' => { 'push' => true } }) }

        schema envelope({ profile: ref('UserProfile') })
        run_test! do |response|
          preferences = response.parsed_body.dig('data', 'profile', 'preferences')
          expect(preferences).to include('email_notifications_enabled' => true, 'push_notifications_enabled' => true)
          expect(user.reload.preferences['theme']).to eq('dark')

          patch '/api/v1/users/profile', params: { profile: { email_notifications_enabled: false } }.to_json,
                                         headers: auth_headers(user)
          expect(user.reload).not_to be_email_notifications_enabled
        end
      end

      response '422', 'an email setting that is neither true nor false' do
        let(:body) { { profile: { email_notifications_enabled: 'maybe' } } }

        schema ref('ErrorResponse')
        run_test! { expect(user.reload).not_to be_email_notifications_enabled }
      end

      response '422', 'a phone with letters' do
        let(:body) { { profile: { phone: 'call me' } } }

        schema ref('ErrorResponse')
        run_test! do
          expect(user.reload.phone).to eq('+1 555 0100')
        end
      end

      response '422', 'younger than 13' do
        let(:body) { { profile: { date_of_birth: 5.years.ago.to_date.iso8601 } } }

        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['message']).to eq('You must be at least 13 years old')
        end
      end

      response '422', 'a date that is not a date' do
        let(:body) { { profile: { date_of_birth: 'April' } } }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/users/profile/avatar' do
    post 'Upload my avatar' do
      tags 'User Profile'
      security [{ bearerAuth: [] }]
      consumes 'multipart/form-data'
      produces 'application/json'
      parameter name: :avatar, in: :formData, type: :file, required: false

      let(:avatar) { Rack::Test::UploadedFile.new(file_fixture('test.jpg'), 'image/jpeg') }

      response '200', 'uploaded' do
        schema envelope({ profile: ref('UserProfile') })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'profile', 'avatar_url')).to be_present
          expect(user.reload.avatar).to be_attached
        end
      end

      response '422', 'not an image' do
        let(:avatar) { Rack::Test::UploadedFile.new(StringIO.new('plain text'), 'text/plain', original_filename: 'a.txt') }

        schema ref('ErrorResponse')
        run_test! do
          expect(user.reload.avatar).not_to be_attached
        end
      end

      response '422', 'no file' do
        let(:avatar) { nil }

        schema ref('ErrorResponse')
        run_test!
      end
    end

    delete 'Remove my avatar' do
      tags 'User Profile'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'removed' do
        before { attach_avatar }

        schema envelope({ profile: ref('UserProfile') })
        run_test! do
          expect(user.reload.avatar).not_to be_attached
        end
      end

      response '422', 'no avatar to remove' do
        schema ref('ErrorResponse')
        run_test!
      end
    end
  end
end
