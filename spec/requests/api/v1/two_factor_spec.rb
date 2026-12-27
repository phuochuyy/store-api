require 'swagger_helper'

# An admin signs in with the password and a code from an authenticator app.
RSpec.describe 'Two-factor sign-in', type: :request do
  extend ContractSchemas
  include ActiveSupport::Testing::TimeHelpers

  let(:password) { 'password123' }
  let(:admin) { create(:user, :admin) }
  let(:new_admin) { create(:user, :admin_without_two_factor) }
  let(:current_user) { admin }
  let(:Authorization) { auth_headers(current_user)['Authorization'] }

  # A code is right for a while around its 30 seconds. The clock stands still, so that none runs out meanwhile.
  before { freeze_time }

  def code_of(user, at: Time.current) = ROTP::TOTP.new(user.reload.two_factor.secret).at(at)

  # A code that is never right: the right ones around now, and the next number that is not one of them.
  def wrong_code(user)
    right = [-60, -30, 0, 30, 60].map { |seconds| code_of(user, at: seconds.seconds.from_now) }
    ('000000'..).find { |code| right.exclude?(code) }
  end

  def api(verb, path, body = {}, token: nil)
    headers = { 'Content-Type' => 'application/json', 'Authorization' => token && "Bearer #{token}" }.compact
    public_send(verb, "/api/v1#{path}", params: verb == :get ? nil : body.to_json, headers: headers)
    response
  end

  def sign_in(user, code = nil, pass: password)
    api(:post, '/auth/login', { email: user.email, password: pass, otp_code: code }.compact)
  end

  def data = response.parsed_body['data']

  def works?(token) = api(:get, '/auth/me', token: token).status == 200

  path '/api/v1/auth/login' do
    post 'Sign in' do
      tags 'Authentication'
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      let(:user) { admin }
      let(:otp_code) { nil }
      let(:body) { { email: user.email, password: password, otp_code: otp_code }.compact }

      response '200', 'an admin with the right code' do
        let(:otp_code) { code_of(admin) }

        schema ref('AuthResponse')
        run_test! do
          expect(works?(data['token'])).to be(true)
          expect(data).not_to have_key('recovery_codes')
        end
      end

      response '403', 'the password alone is not enough' do
        schema ref('LoginRefusedResponse')
        run_test! do
          expect(response.parsed_body).to include('two_factor_required' => true)
          expect(response.parsed_body.keys).not_to include('data', 'two_factor_setup')
          expect(response.body).not_to include(admin.two_factor.secret)
        end
      end

      response '403', 'the first time, the answer has what an authenticator app needs' do
        let(:user) { new_admin }

        schema ref('LoginRefusedResponse')
        run_test! do
          setup = response.parsed_body['two_factor_setup']
          expect(setup['secret']).to eq(new_admin.reload.two_factor.secret)
          expect(setup['otpauth_uri']).to start_with('otpauth://totp/Store%20API:').and include(setup['secret'])
        end
      end

      response '401', 'a wrong code' do
        let(:otp_code) { wrong_code(admin) }

        schema ref('LoginRefusedResponse')
        run_test! do
          expect(response.parsed_body).to include('two_factor_required' => true,
                                                  'message' => 'Invalid two-factor code')
        end
      end

      response '429', 'after five wrong codes' do
        before { 5.times { sign_in(admin, wrong_code(admin)) } }

        let(:otp_code) { code_of(admin) }

        schema ref('LoginRefusedResponse')
        run_test!
      end
    end
  end

  path '/api/v1/auth/two_factor/recovery_codes' do
    post 'Replace my recovery codes (admin)' do
      tags 'Authentication'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      let!(:old_code) { admin.two_factor.replace_recovery_codes!.first }
      let(:body) { { otp_code: code_of(admin) } }

      response '200', 'new codes; the old ones stop working' do
        schema envelope({ recovery_codes: { type: :array, items: { type: :string } } })
        run_test! do
          codes = data['recovery_codes']
          expect(codes.uniq.size).to eq(10)
          expect(sign_in(admin, old_code)).to have_http_status(:unauthorized)
          expect(sign_in(admin, codes.last)).to have_http_status(:ok)
        end
      end

      response '422', 'the token alone is not enough' do
        let(:body) { {} }

        schema ref('ErrorResponse')
        run_test!
      end

      response '422', 'a wrong code' do
        let(:body) { { otp_code: wrong_code(admin) } }

        schema ref('ErrorResponse')
        run_test!
      end

      response '429', 'after five wrong codes, wherever they were tried' do
        before { 5.times { sign_in(admin, wrong_code(admin)) } }

        schema ref('ErrorResponse')
        run_test!
      end

      response '403', 'customers have no second factor' do
        let(:current_user) { create(:user) }

        schema ref('ErrorResponse')
        run_test!
      end

      response '401', 'no token' do
        let(:Authorization) { nil }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/auth/two_factor/reset' do
    post 'Move two-factor sign-in to another phone (admin)' do
      tags 'Authentication'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      let(:body) { { otp_code: code_of(admin) } }

      response '200', 'signed out everywhere; the next sign-in sets it up again' do
        run_test! do
          expect(works?(self.Authorization.split.last)).to be(false)
          expect(sign_in(admin).parsed_body).to have_key('two_factor_setup')
        end
      end

      response '422', 'a wrong code' do
        let(:body) { { otp_code: wrong_code(admin) } }

        schema ref('ErrorResponse')
        run_test! { expect(admin.reload.two_factor).to be_enabled }
      end

      response '403', 'customers have no second factor' do
        let(:current_user) { create(:user) }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  describe 'setting it up' do
    it 'takes a code from the app, answers recovery codes once and signs in' do
      sign_in(new_admin)
      expect(sign_in(new_admin, code_of(new_admin))).to have_http_status(:ok)

      expect(data['recovery_codes'].size).to eq(10)
      expect(data['recovery_codes']).to all(match(/\A([A-Z2-7]{4}-){3}[A-Z2-7]{4}\z/))
      expect(works?(data['token'])).to be(true)

      travel 1.minute
      sign_in(new_admin, code_of(new_admin))
      expect(data).not_to have_key('recovery_codes')
    end

    it 'does not happen with a wrong code' do
      sign_in(new_admin)

      expect(sign_in(new_admin, wrong_code(new_admin))).to have_http_status(:unauthorized)
      expect(new_admin.reload.two_factor).not_to be_enabled
    end

    it 'starts anew each time, so a secret somebody saw before is worth nothing' do
      seen = sign_in(new_admin).parsed_body.dig('two_factor_setup', 'secret')
      sign_in(new_admin)

      expect(sign_in(new_admin, ROTP::TOTP.new(seen).now)).to have_http_status(:unauthorized)
      expect(sign_in(new_admin, code_of(new_admin))).to have_http_status(:ok)
    end

    it 'shows nothing without the password' do
      expect(sign_in(new_admin, pass: 'wrong').parsed_body)
        .to eq('success' => false, 'message' => 'Invalid email or password')
      expect(TwoFactor.count).to eq(0)
    end

    it 'ends the sessions that began with a password alone' do
      old = Auth::AuthService.issue_tokens(new_admin)
      sign_in(new_admin)
      sign_in(new_admin, code_of(new_admin))

      expect(works?(old[:token])).to be(false)
      expect(api(:post, '/auth/refresh_token', { refresh_token: old[:refresh_token] }))
        .to have_http_status(:unauthorized)
    end
  end

  describe 'a token of an admin without a second factor' do
    it 'is not accepted, nor exchanged for another' do
      tokens = Auth::AuthService.issue_tokens(new_admin)

      expect(works?(tokens[:token])).to be(false)
      expect(api(:post, '/auth/refresh_token', { refresh_token: tokens[:refresh_token] }))
        .to have_http_status(:unauthorized)
    end

    it 'includes that of a customer who became an admin' do
      customer = create(:user)
      token = Auth::AuthService.issue_tokens(customer)[:token]
      expect(works?(token)).to be(true)

      customer.admin!
      expect(works?(token)).to be(false)
    end
  end

  it 'gives no tokens to whoever registers another admin' do
    fields = { name: 'Bob Stone', first_name: 'Bob', last_name: 'Stone', email: 'bob@example.com', role: 'admin',
               password: password, password_confirmation: password }

    expect(api(:post, '/auth/register', fields, token: generate_jwt_token(admin))).to have_http_status(:created)
    expect(data.keys).to include('user')
    expect(data.keys).not_to include('token', 'refresh_token')
    expect(sign_in(User.find_by(email: 'bob@example.com')).parsed_body).to have_key('two_factor_setup')
  end

  it 'asks customers for nothing' do
    expect(sign_in(create(:user))).to have_http_status(:ok)
    expect(TwoFactor.count).to eq(0)
  end

  describe 'a code' do
    it 'works once' do
      code = code_of(admin)

      expect([sign_in(admin, code).status, sign_in(admin, code).status]).to eq([200, 401])
    end

    it 'may be written with a space' do
      expect(sign_in(admin, code_of(admin).insert(3, ' '))).to have_http_status(:ok)
    end

    it 'still works half a minute later, and not after that' do
      code = code_of(admin, at: 30.seconds.ago)
      older = code_of(admin, at: 90.seconds.ago)

      expect([sign_in(admin, older).status, sign_in(admin, code).status]).to eq([401, 200])
    end

    it 'can be a recovery code, which works once too' do
      recovery_code = admin.two_factor.replace_recovery_codes!.first

      expect([sign_in(admin, recovery_code.downcase).status, sign_in(admin, recovery_code).status]).to eq([200, 401])
      expect(admin.reload.two_factor.recovery_code_digests.size).to eq(9)
    end

    it 'may be anything at all without an error' do
      [[], ['1'], { 'a' => 'b' }, 123, true, 'x' * 10_000, '１２３４５６'].each do |code|
        expect([401, 403, 429]).to include(sign_in(admin, code).status), code.inspect
      end
    end
  end

  describe 'wrong codes' do
    it 'lock the second step for 15 minutes' do
      5.times { sign_in(admin, wrong_code(admin)) }
      expect(sign_in(admin, code_of(admin))).to have_http_status(:too_many_requests)

      travel 14.minutes
      expect(sign_in(admin, code_of(admin))).to have_http_status(:too_many_requests)

      travel 2.minutes
      expect(sign_in(admin, code_of(admin))).to have_http_status(:ok)
    end

    it 'are forgotten after a right one' do
      4.times { sign_in(admin, wrong_code(admin)) }
      sign_in(admin, code_of(admin))
      travel 1.minute
      4.times { sign_in(admin, wrong_code(admin)) }

      expect(sign_in(admin, code_of(admin))).to have_http_status(:ok)
    end

    it 'are not counted without the password, so nobody can lock an admin out' do
      6.times { sign_in(admin, wrong_code(admin), pass: 'wrong') }

      expect(sign_in(admin, code_of(admin))).to have_http_status(:ok)
    end
  end

  it 'keeps the secret and the recovery codes unreadable in the database' do
    codes = admin.two_factor.replace_recovery_codes!
    row = TwoFactor.connection.select_one('SELECT * FROM two_factors').to_s

    expect(row).not_to include(admin.two_factor.secret)
    codes.each { |code| expect(row).not_to include(code, code.delete('-')) }
  end
end
