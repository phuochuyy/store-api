require 'rails_helper'

RSpec.describe Auth::Jwt::DecodeService, type: :service do
  let(:user) { create(:user, email: 'test@example.com', role: 'admin') }

  describe '.decode' do
    context 'with valid token' do
      let(:valid_token) do
        payload = {
          user_id: user.id,
          email: user.email,
          role: user.role,
          jti: SecureRandom.uuid,
          token_version: 0,
          iat: Time.current.to_i,
          exp: 1.hour.from_now.to_i
        }
        JWT.encode(payload, Auth::Jwt::Config::SECRET_KEY, 'HS256')
      end

      it 'decodes token successfully' do
        result = described_class.decode(valid_token)

        expect(result).to be_present
        expect(result['user_id']).to eq(user.id)
        expect(result['email']).to eq(user.email)
        expect(result['role']).to eq(user.role)
      end

      it 'returns payload with all expected fields' do
        result = described_class.decode(valid_token)

        expect(result).to include(
          'user_id' => user.id,
          'email' => user.email,
          'role' => user.role,
          'iat' => be_present,
          'exp' => be_present
        )
      end
    end

    context 'with invalid token' do
      it 'returns nil for malformed token' do
        result = described_class.decode('invalid-token')
        expect(result).to be_nil
      end

      it 'returns nil for token with wrong secret' do
        wrong_secret_token = JWT.encode({ user_id: user.id }, 'wrong-secret')
        result = described_class.decode(wrong_secret_token)
        expect(result).to be_nil
      end

      # Regression: the signing key used to fall back to this public string whenever
      # credentials could not be read, which let anyone forge tokens.
      it 'rejects a token signed with the old hard-coded fallback secret' do
        forged = JWT.encode({ user_id: user.id, role: 'admin', exp: 1.hour.from_now.to_i }, 'fallback_secret_key',
                            'HS256')

        expect(Auth::Jwt::Config::SECRET_KEY).not_to eq('fallback_secret_key')
        expect(described_class.decode(forged)).to be_nil
      end

      it 'returns nil for expired token' do
        expired_payload = {
          user_id: user.id,
          email: user.email,
          role: user.role,
          jti: SecureRandom.uuid,
          token_version: 0,
          iat: 2.days.ago.to_i,
          exp: 1.day.ago.to_i
        }
        expired_token = JWT.encode(expired_payload, Auth::Jwt::Config::SECRET_KEY, 'HS256')

        result = described_class.decode(expired_token)
        expect(result).to be_nil
      end

      it 'returns nil for token with invalid algorithm' do
        invalid_algo_token = JWT.encode({ user_id: user.id }, Auth::Jwt::Config::SECRET_KEY, 'HS512')
        result = described_class.decode(invalid_algo_token)
        expect(result).to be_nil
      end

      it 'returns nil for a token without an id, because it could not be revoked' do
        payload = JWT.decode(Auth::Jwt::EncodeService.encode(user), nil, false).first
        token = ->(claims) { JWT.encode(claims, Auth::Jwt::Config::SECRET_KEY, 'HS256') }

        expect(described_class.decode(token.call(payload))).to be_present
        expect(described_class.decode(token.call(payload.except('jti')))).to be_nil
        expect(described_class.validate_token(token.call(payload.except('jti')))[:error]).to eq('Invalid token')
      end

      it 'returns nil after the user signed out' do
        token = Auth::Jwt::EncodeService.encode(user)
        user.sign_out_everywhere!

        expect(described_class.decode(token)).to be_nil
      end
    end

    context 'with nil or empty token' do
      it 'returns nil for nil token' do
        result = described_class.decode(nil)
        expect(result).to be_nil
      end

      it 'returns nil for empty token' do
        result = described_class.decode('')
        expect(result).to be_nil
      end

      it 'returns nil for whitespace token' do
        result = described_class.decode('   ')
        expect(result).to be_nil
      end
    end
  end

  describe '.decode_refresh_token' do
    let(:refresh_token) do
      payload = {
        user_id: user.id,
        type: 'refresh',
        jti: SecureRandom.uuid,
        token_version: 0,
        iat: Time.current.to_i,
        exp: 7.days.from_now.to_i
      }
      JWT.encode(payload, Auth::Jwt::Config::SECRET_KEY, 'HS256')
    end

    it 'returns payload for valid refresh token' do
      result = described_class.decode_refresh_token(refresh_token)
      expect(result).to be_present
      expect(result['type']).to eq('refresh')
      expect(result['user_id']).to eq(user.id)
    end

    it 'returns nil for non-refresh token' do
      payload = {
        user_id: user.id,
        email: user.email,
        role: user.role,
        jti: SecureRandom.uuid,
        token_version: 0,
        iat: Time.current.to_i,
        exp: 1.hour.from_now.to_i
      }
      token = JWT.encode(payload, Auth::Jwt::Config::SECRET_KEY, 'HS256')

      result = described_class.decode_refresh_token(token)
      expect(result).to be_nil
    end
  end

  describe '.validate_token' do
    let(:valid_token) do
      payload = {
        user_id: user.id,
        email: user.email,
        role: user.role,
        jti: SecureRandom.uuid,
        token_version: 0,
        iat: Time.current.to_i,
        exp: 1.hour.from_now.to_i
      }
      JWT.encode(payload, Auth::Jwt::Config::SECRET_KEY, 'HS256')
    end

    it 'returns valid result for valid token' do
      result = described_class.validate_token(valid_token)

      expect(result[:valid]).to be true
      expect(result[:user]).to eq(user)
      expect(result[:payload]).to be_present
    end

    it 'returns invalid result for blank token' do
      result = described_class.validate_token('')

      expect(result[:valid]).to be false
      expect(result[:error]).to eq('Token not provided')
    end

    it 'returns invalid result for expired token' do
      expired_payload = {
        user_id: user.id,
        email: user.email,
        role: user.role,
        jti: SecureRandom.uuid,
        token_version: 0,
        iat: 2.days.ago.to_i,
        exp: 1.day.ago.to_i
      }
      expired_token = JWT.encode(expired_payload, Auth::Jwt::Config::SECRET_KEY, 'HS256')

      result = described_class.validate_token(expired_token)

      expect(result[:valid]).to be false
      expect(result[:error]).to be_present
    end

    it 'returns invalid result after the user signed out' do
      valid_token
      user.sign_out_everywhere!

      expect(described_class.validate_token(valid_token))
        .to eq(valid: false, error: 'Token has been revoked (user logged out)')
    end
  end

  describe '.expired?' do
    let(:valid_token) do
      payload = {
        user_id: user.id,
        email: user.email,
        role: user.role,
        jti: SecureRandom.uuid,
        token_version: 0,
        iat: Time.current.to_i,
        exp: 1.hour.from_now.to_i
      }
      JWT.encode(payload, Auth::Jwt::Config::SECRET_KEY, 'HS256')
    end

    it 'returns false for valid token' do
      result = described_class.expired?(valid_token)
      expect(result).to be false
    end

    it 'returns true for expired token' do
      expired_payload = {
        user_id: user.id,
        email: user.email,
        role: user.role,
        jti: SecureRandom.uuid,
        token_version: 0,
        iat: 2.days.ago.to_i,
        exp: 1.day.ago.to_i
      }
      expired_token = JWT.encode(expired_payload, Auth::Jwt::Config::SECRET_KEY, 'HS256')

      result = described_class.expired?(expired_token)
      expect(result).to be true
    end
  end
end
