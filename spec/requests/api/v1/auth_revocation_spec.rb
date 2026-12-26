require 'rails_helper'

# Revoking tokens issued by the real login endpoint.
RSpec.describe 'Token revocation', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  # Clients commonly send a hashed device fingerprint; it ends up in both tokens.
  let(:headers) { { 'Content-Type' => 'application/json', 'X-Device-ID' => Digest::SHA256.hexdigest('iPhone') } }

  def login
    post '/api/v1/auth/login', params: { email: user.email, password: 'password123' }.to_json, headers: headers
    expect(response).to have_http_status(:ok)
    response.parsed_body['data'].slice('token', 'refresh_token')
  end

  def refresh(refresh_token)
    post '/api/v1/auth/refresh_token', params: { refresh_token: refresh_token }.to_json, headers: headers
  end

  def bearer(token) = headers.merge('Authorization' => "Bearer #{token}")

  it 'a refresh token cannot be used twice, however it is written' do
    refresh_token = login['refresh_token']

    refresh(refresh_token)
    expect(response).to have_http_status(:ok)

    # Base64 may end with a "=", so both are the same token (KI-063).
    [refresh_token, "#{refresh_token}="].each do |used|
      refresh(used)
      expect(response).to have_http_status(:unauthorized)
    end
  end

  it 'revokes every existing session while permitting immediate login in the same second' do
    freeze_time do
      first = login
      other = login
      get '/api/v1/auth/me', headers: bearer(other['token'])
      expect(response).to have_http_status(:ok)
      post '/api/v1/auth/logout', headers: bearer(first['token'])
      expect(response).to have_http_status(:ok)
      get '/api/v1/auth/me', headers: bearer(other['token'])
      expect(response).to have_http_status(:unauthorized)
      refresh(other['refresh_token'])
      expect(response).to have_http_status(:unauthorized)
      get '/api/v1/auth/me', headers: bearer(login['token'])
      expect(response).to have_http_status(:ok)
    end
  end

  it 'logout revokes the access token' do
    token = login['token']
    get '/api/v1/auth/me', headers: bearer(token)
    expect(response).to have_http_status(:ok)

    post '/api/v1/auth/logout', headers: bearer(token)
    expect(response).to have_http_status(:ok)

    get '/api/v1/auth/me', headers: bearer(token)
    expect(response).to have_http_status(:unauthorized)
  end

  it 'only accepts access tokens for authenticated API requests' do
    get '/api/v1/auth/me', headers: bearer(login['refresh_token'])
    expect(response).to have_http_status(:unauthorized)
  end

  it 'does not need Redis' do
    allow(Redis).to receive(:new).and_raise(Redis::CannotConnectError, 'Redis is down')
    refresh_token = login['refresh_token']

    refresh(refresh_token)
    expect(response).to have_http_status(:ok)
    refresh(refresh_token)
    expect(response).to have_http_status(:unauthorized)
  end

  # Nobody knows whether the tokens were revoked. A 401 would make the shop forget tokens that are good.
  context 'when DynamoDB is off' do
    it 'accepts no token, and does not say that they are bad' do
      tokens = login
      turn_off_dynamodb
      expect(ErrorReport).to receive(:call).with(Auth::Jwt::RevokedTokens::Unavailable, anything).twice

      get '/api/v1/auth/me', headers: bearer(tokens['token'])
      expect(response).to have_http_status(:service_unavailable)
      expect(response.parsed_body['message'])
        .to eq('Signing in is not available right now. Please try again later.')

      refresh(tokens['refresh_token'])
      expect(response).to have_http_status(:service_unavailable)

      WebMock.reset!
      refresh(tokens['refresh_token'])
      expect(response).to have_http_status(:ok)
    end

    it 'gives no new tokens for a refresh token that it could not revoke' do
      refresh_token = login['refresh_token']
      stub_request(:post, 'http://localhost:8001/')
        .with(headers: { 'X-Amz-Target' => 'DynamoDB_20120810.PutItem' }).to_raise(Errno::ECONNREFUSED)
      allow(Auth::Jwt::RevokedTokens).to receive(:include?).and_return(false)

      refresh(refresh_token)

      expect(response).to have_http_status(:service_unavailable)
      expect(response.parsed_body).not_to have_key('data')
    end

    it 'still tells a bad token from a good one, and shows the products to everybody' do
      token = login['token']
      turn_off_dynamodb

      get '/api/v1/auth/me', headers: bearer("#{token}x")
      expect(response).to have_http_status(:unauthorized)

      [bearer(token), headers].each do |shopper|
        get '/api/v1/products', headers: shopper
        expect(response).to have_http_status(:ok)
      end
    end

    it 'still signs in' do
      turn_off_dynamodb
      login
    end
  end
end
