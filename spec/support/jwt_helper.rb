# frozen_string_literal: true

module JwtHelper
  def generate_jwt_token(user, expires_in: 1.hour)
    Auth::Jwt::EncodeService.encode(user, expiry: expires_in)
  end

  def auth_headers(user)
    {
      'Content-Type' => 'application/json',
      'Authorization' => "Bearer #{generate_jwt_token(user)}"
    }
  end

  def revoke(token)
    Auth::Jwt::RevokedTokens.add(Auth::Jwt::DecodeService.decode_raw(token))
  end

  # DynamoDB accepts no connection, for the rest of the example.
  def turn_off_dynamodb
    stub_request(:post, 'http://localhost:8001/').to_raise(Errno::ECONNREFUSED)
  end
end

RSpec.configure do |config|
  config.include JwtHelper

  # Nothing is deleted between the examples: every token has an id of its own.
  config.before(:suite) { Auth::Jwt::RevokedTokens.create_table }
end
