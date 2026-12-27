# frozen_string_literal: true

module Auth
  module Jwt
    class DecodeService
      class << self
        # What is in a token that we signed and that has not expired. It may have been revoked: see decode.
        def decode_raw(token)
          return nil if token.blank?

          decoded_token = JWT.decode(token, Config::SECRET_KEY, true, { algorithm: Config::ALGORITHM })
          decoded_token.first
        rescue JWT::DecodeError, JWT::ExpiredSignature, JWT::VerificationError => e
          Rails.logger.error "JWT decode error: #{e.message}"
          nil
        end

        # @raise [RevokedTokens::Unavailable]
        def decode(token)
          payload = decode_raw(token)
          return nil unless payload && payload['jti']

          user = User.find_by(id: payload['user_id'])
          return nil unless user && current_session?(payload, user)
          return nil if RevokedTokens.include?(payload['jti'])

          payload
        end

        def decode_refresh_token(token)
          payload = decode(token)
          return nil unless payload
          return nil unless payload['type'] == 'refresh'

          payload
        end

        def decode_password_reset_token(token)
          payload = decode(token)
          return nil unless payload
          return nil unless payload['type'] == 'password_reset'

          payload
        end

        def decode_email_verification_token(token)
          payload = decode(token)
          return nil unless payload
          return nil unless payload['type'] == 'email_verification'

          payload
        end

        def expired?(token)
          payload = decode(token)
          return true unless payload

          exp = payload['exp']
          return true unless exp

          Time.current.to_i > exp
        end

        def expiry_time(token)
          payload = decode(token)
          return nil unless payload

          exp = payload['exp']
          return nil unless exp

          Time.zone.at(exp)
        end

        def time_until_expiry(token)
          exp_time = expiry_time(token)
          return nil unless exp_time

          exp_time - Time.current
        end

        # @raise [RevokedTokens::Unavailable]
        def validate_token(token)
          return { valid: false, error: 'Token not provided' } if token.blank?

          payload = decode_raw(token)
          unless payload && payload['exp'] && payload['jti'] && [nil, 'access'].include?(payload['type'])
            return { valid: false, error: 'Invalid token' }
          end

          user = User.find_by(id: payload['user_id'])
          return { valid: false, error: 'User not found' } unless user
          unless current_session?(payload, user)
            return { valid: false, error: 'Token has been revoked (user logged out)' }
          end
          return { valid: false, error: 'Token has been revoked' } if RevokedTokens.include?(payload['jti'])

          { valid: true, user: user, payload: payload }
        end

        private

        # Signing out raises token_version, which ends every session at once.
        def current_session?(payload, user)
          payload['token_version'] == user.token_version && !user.two_factor_missing?
        end
      end
    end
  end
end
