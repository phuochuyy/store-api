require 'swagger_helper'

RSpec.describe 'Authentication API', type: :request do
  extend ContractSchemas

  let(:password) { 'password123' }
  let!(:user) { create(:user, email: 'ann@example.com', password: password, password_confirmation: password) }
  let(:current_user) { user }
  let(:Authorization) { auth_headers(current_user)['Authorization'] }

  def sign_in(email: user.email, pass: password)
    post '/api/v1/auth/login', params: { email: email, password: pass }.to_json,
                               headers: { 'Content-Type' => 'application/json' }
    response.parsed_body['data']
  end

  path '/api/v1/auth/login' do
    post 'Sign in' do
      tags 'Authentication'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      let(:body) { { email: 'ANN@example.com ', password: password } }

      response '200', 'signed in; the email is matched in any case' do
        schema ref('AuthResponse')
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'user', 'id')).to eq(user.id)
        end
      end

      response '401', 'a wrong password gets the same answer as an unknown email' do
        let(:body) { { email: user.email, password: 'wrong-password' } }

        schema ref('ErrorResponse')
        run_test! do |response|
          expect(response.parsed_body['message']).to eq('Invalid email or password')
        end
      end

      response '400', 'password missing' do
        let(:body) { { email: user.email } }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/auth/register' do
    post 'Create an account' do
      tags 'Authentication'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      let(:body) do
        { name: 'Bob Stone', first_name: 'Bob', last_name: 'Stone', email: 'bob@example.com',
          password: 'Secret123!', password_confirmation: 'Secret123!', role: 'admin' }
      end

      response '201', 'a customer, even when someone asks for admin' do
        schema ref('AuthResponse')
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'user')).to include('email' => 'bob@example.com',
                                                                      'role' => 'customer')
        end
      end

      response '422', 'email taken' do
        let(:body) { { name: 'Ann', email: user.email, password: 'Secret123!', password_confirmation: 'Secret123!' } }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/auth/me' do
    get 'The signed-in user' do
      tags 'Authentication'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      response '200', 'me' do
        schema({ type: :object, required: %w[success data], properties: { data: ref('User') } })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'email')).to eq(user.email)
        end
      end

      response '401', 'no token' do
        let(:Authorization) { nil }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/auth/logout' do
    post 'Sign out everywhere' do
      tags 'Authentication'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      let(:tokens) { sign_in }
      let(:Authorization) { "Bearer #{tokens['token']}" }

      response '200', 'the token stops working' do
        run_test! do
          get '/api/v1/auth/me', headers: { 'Authorization' => "Bearer #{tokens['token']}" }
          expect(response).to have_http_status(:unauthorized)
        end
      end
    end
  end

  path '/api/v1/auth/refresh_token' do
    post 'Exchange a refresh token' do
      tags 'Authentication'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      let(:tokens) { sign_in }
      let(:body) { { refresh_token: tokens['refresh_token'] } }

      response '200', 'a new pair' do
        schema({ type: :object, required: %w[success data], properties: { data: ref('AuthTokens') } })
        run_test! do |response|
          expect(response.parsed_body.dig('data', 'refresh_token')).not_to eq(tokens['refresh_token'])
        end
      end

      response '401', 'a refresh token used twice' do
        before do
          post '/api/v1/auth/refresh_token', params: { refresh_token: tokens['refresh_token'] }.to_json,
                                             headers: { 'Content-Type' => 'application/json' }
        end

        schema ref('ErrorResponse')
        run_test!
      end

      response '503', 'tokens cannot be checked' do
        before do
          tokens
          turn_off_dynamodb
        end

        schema ref('ErrorResponse')
        run_test!
      end

      response '400', 'no refresh token' do
        let(:body) { {} }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/auth/verify_email' do
    get 'Verify an email address' do
      tags 'Authentication'
      produces 'application/json'
      parameter name: :token, in: :query, type: :string, required: false

      let(:unverified) do
        create(:user, email_verified_at: nil).tap(&:generate_email_verification_token!)
      end
      let(:token) { unverified.email_verification_token }

      response '200', 'verified, without any secret of the account' do
        schema envelope({ user: ref('User') })
        run_test! do |response|
          expect(unverified.reload.email_verified?).to be true
          expect(response.body).not_to include('password_digest', 'token_version', 'email_verification_token')
        end
      end

      response '404', 'unknown token' do
        let(:token) { 'nope' }

        schema ref('ErrorResponse')
        run_test!
      end

      response '400', 'no token' do
        let(:token) { nil }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/auth/resend_verification' do
    post 'Send the verification email again' do
      tags 'Authentication'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      response '200', 'the same answer for an address without an account' do
        let(:body) { { email: 'nobody@example.com' } }

        run_test! do |response|
          expect(response.parsed_body['message']).to start_with('If the account exists')
        end
      end

      response '400', 'no email' do
        let(:body) { {} }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/auth/revoke_all_tokens' do
    post "Sign out all of a user's sessions (admin)" do
      tags 'Authentication'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      let(:body) { { user_id: user.id } }

      response '200', "the user's tokens stop working" do
        let(:current_user) { create(:user, :admin) }
        let!(:old_token) { auth_headers(user)['Authorization'] }

        run_test! do
          get '/api/v1/auth/me', headers: { 'Authorization' => old_token }
          expect(response).to have_http_status(:unauthorized)
        end
      end

      response '404', 'unknown user' do
        let(:current_user) { create(:user, :admin) }
        let(:body) { { user_id: 0 } }

        schema ref('ErrorResponse')
        run_test!
      end

      response '403', 'customers cannot revoke sessions' do
        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/auth/password/reset' do
    post 'Ask for a password reset email' do
      tags 'Authentication'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      response '200', 'a token for a real account' do
        let(:body) { { email: user.email } }

        run_test! do
          expect(user.password_reset_tokens.count).to eq(1)
        end
      end

      response '200', 'the same answer without an account' do
        let(:body) { { email: 'nobody@example.com' } }

        run_test!
      end
    end
  end

  path '/api/v1/auth/password/reset/confirm' do
    post 'Set a new password with a reset token' do
      tags 'Authentication'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      let(:reset) { user.generate_password_reset_token }
      let(:body) { { token: reset.token, new_password: 'NewSecret123!', password_confirmation: 'NewSecret123!' } }

      response '200', 'the new password works' do
        run_test! do
          expect(user.reload.authenticate('NewSecret123!')).to be_truthy
        end
      end

      response '404', 'a token used before' do
        before do
          post '/api/v1/auth/password/reset/confirm', params: body.to_json,
                                                      headers: { 'Content-Type' => 'application/json' }
        end

        schema ref('ErrorResponse')
        run_test!
      end

      response '400', 'passwords differ' do
        let(:body) { { token: reset.token, new_password: 'NewSecret123!', password_confirmation: 'Other123!' } }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/auth/password/change' do
    post 'Change my password' do
      tags 'Authentication'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      let(:body) do
        { current_password: password, new_password: 'NewSecret123!', password_confirmation: 'NewSecret123!' }
      end

      response '200', 'other sessions are signed out; the answer carries new tokens' do
        schema({ type: :object, required: %w[success data], properties: { data: ref('AuthTokens') } })
        run_test! do
          old_token = send(:Authorization)
          get '/api/v1/auth/me', headers: { 'Authorization' => old_token }
          expect(response).to have_http_status(:unauthorized)
        end
      end

      response '401', 'wrong current password' do
        let(:body) do
          { current_password: 'wrong', new_password: 'NewSecret123!', password_confirmation: 'NewSecret123!' }
        end

        schema ref('ErrorResponse')
        run_test! do
          expect(user.reload.authenticate(password)).to be_truthy
        end
      end

      response '400', 'passwords differ' do
        let(:body) { { current_password: password, new_password: 'NewSecret123!', password_confirmation: 'x' } }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end
end
