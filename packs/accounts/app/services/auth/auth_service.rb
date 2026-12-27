require 'digest'

module Auth
  # User authentication service: login, register, refresh_token, logout, get_current_user.
  # Integrates JWT and optional email verification.
  class AuthService
    class << self
      # Login: find user by email (case-insensitive), verify password and optional email_verified, and the second
      # factor of an admin; return tokens + user (+ recovery_codes when that has just been set up).
      # @param client [Hash] device_id: and ip_address:, which the tokens are tied to
      def login(email, password, otp_code: nil, require_email_verification: false, **client)
        ip_address = client[:ip_address]
        normalized_email = email.to_s.strip.downcase
        return { success: false, error: 'Email is required' } if normalized_email.blank?
        return { success: false, error: 'Password is required' } if password.blank?

        user = User.find_by(email: normalized_email)

        unless user
          Rails.logger.warn "Failed login attempt for an unknown email from IP: #{ip_address}"
          return { success: false, error: 'Invalid email or password' }
        end

        unless user.authenticate(password)
          Rails.logger.warn "Failed login attempt for user: #{user.id} (wrong password) from IP: #{ip_address}"
          return { success: false, error: 'Invalid email or password' }
        end

        if require_email_verification && !user.email_verified?
          Rails.logger.info "Login blocked for user: #{user.id} (email not verified)"
          return {
            success: false,
            error: 'Email not verified',
            requires_verification: true,
            message: 'Please verify your email before logging in'
          }
        end

        second_step = user.admin? ? TwoFactorService.sign_in(user, otp_code) : { success: true }
        unless second_step[:success]
          Rails.logger.info "Login of user: #{user.id} stopped at the second factor " \
                            "(#{second_step[:reason]}) from IP: #{ip_address}"
          return second_step
        end

        Rails.logger.info "Successful login for user: #{user.id} from IP: #{ip_address}"

        tokens = generate_tokens(user, **client)
        user_data = UserSerializer.new(user).as_json

        {
          success: true,
          message: 'Login successful',
          tokens: tokens,
          user: user_data,
          recovery_codes: second_step[:recovery_codes]
        }
      end

      # Register new user from user_params; send verification email if configured; return tokens + user (+ email_verification_required if unverified).
      # An admin gets no tokens: they sign in themselves, and set up their second factor.
      def register(user_params, device_id: nil, ip_address: nil)
        user_params[:email] = user_params[:email].to_s.strip.downcase if user_params[:email].present?

        user = User.new(user_params)

        if user.save
          Rails.logger.info "New user registered: #{user.id} from IP: #{ip_address}"

          begin
            EmailVerificationMailer.verification_email(user).deliver_later if user.email_verification_token.present?
          rescue StandardError => e
            ErrorReport.call(e, 'Failed to send verification email')
          end

          tokens = user.admin? ? {} : generate_tokens(user, device_id: device_id, ip_address: ip_address)
          user_data = UserSerializer.new(user).as_json

          {
            success: true,
            message: 'User registered successfully',
            tokens: tokens,
            user: user_data,
            email_verification_required: !user.email_verified?,
            message_detail: user.email_verified? ? nil : 'Please check your email to verify your account'
          }
        else
          Rails.logger.warn "Registration failed from IP: #{ip_address} - " \
                            "Errors: #{user.errors.full_messages.join(', ')}"

          {
            success: false,
            message: 'Validation failed',
            errors: user.errors.full_messages
          }
        end
      end

      # A new pair of tokens for a refresh token, which works only once.
      # @raise [Auth::Jwt::RevokedTokens::Unavailable]
      def refresh_token(refresh_token_param, old_access_token: nil, device_id: nil, ip_address: nil)
        return { success: false, error: 'Refresh token is required' } if refresh_token_param.blank?

        payload = Auth::Jwt::DecodeService.decode_refresh_token(refresh_token_param)

        if payload.nil?
          legacy = Auth::Jwt::DecodeService.decode(refresh_token_param)
          payload = legacy if legacy && [nil, 'access'].include?(legacy['type'])
        end

        return { success: false, error: 'Invalid or expired refresh token' } unless payload

        user = User.find_by(id: payload['user_id'])
        return { success: false, error: 'User not found' } unless user

        unless payload.fetch('token_version', 0) == user.token_version
          return { success: false, error: 'Invalid or expired refresh token' }
        end

        if payload['device_id'].present? && device_id.present? && payload['device_id'] != device_id
          Rails.logger.warn "Device mismatch for user #{user.id}: " \
                            "token has #{payload['device_id']}, request has #{device_id}"
          return { success: false, error: 'Device mismatch' }
        end

        # Validate IP hash if present in token
        # Note: IP validation is lenient - IP can change (mobile, VPN) so we only warn
        # but don't block. This prevents false positives while still detecting suspicious activity.
        if payload['ip_hash'].present? && ip_address.present?
          expected_ip_hash = Digest::SHA256.hexdigest(ip_address.to_s)[0..15]
          unless payload['ip_hash'] == expected_ip_hash
            Rails.logger.warn "IP mismatch for user #{user.id}: " \
                              "token has #{payload['ip_hash']}, request has #{expected_ip_hash}"
            # Don't block - IP can change legitimately (mobile, VPN, etc.)
            # But log for security monitoring
          end
        end

        unless Auth::Jwt::RevokedTokens.add(payload) # another request used it at the same moment
          return { success: false, error: 'Invalid or expired refresh token' }
        end

        revoke(old_access_token)

        # Generate new tokens with same device_id and ip_address from refresh token
        tokens = generate_tokens(
          user,
          device_id: device_id || payload['device_id'],
          ip_address: ip_address
        )

        {
          success: true,
          message: 'Token refreshed successfully',
          tokens: tokens
        }
      end

      # Ends every session of the user.
      def logout(user)
        user.sign_out_everywhere!
        { success: true, message: 'Logged out successfully' }
      end

      # Return serialized user data for API (auth/me); returns error if user nil.
      def get_current_user(user)
        return { success: false, error: 'Not authenticated' } unless user

        user_data = UserSerializer.new(user).as_json

        {
          success: true,
          user: user_data
        }
      end

      # A new access and refresh token pair for the user, e.g. after a password change.
      def issue_tokens(user, device_id: nil, ip_address: nil)
        generate_tokens(user, device_id: device_id, ip_address: ip_address)
      end

      private

      # The access token that is replaced. It expires soon anyway, so the new tokens are given even if this fails.
      def revoke(access_token)
        payload = Auth::Jwt::DecodeService.decode_raw(access_token)
        Auth::Jwt::RevokedTokens.add(payload) if payload&.key?('jti')
      rescue Auth::Jwt::RevokedTokens::Unavailable => e
        ErrorReport.call(e, 'Could not revoke an access token')
      end

      def generate_tokens(user, device_id: nil, ip_address: nil)
        access_token = Auth::Jwt::EncodeService.encode(user, device_id: device_id, ip_address: ip_address)
        refresh_token = Auth::Jwt::EncodeService.encode_refresh_token(user, device_id: device_id,
                                                                            ip_address: ip_address)

        {
          token: access_token,
          refresh_token: refresh_token
        }
      end
    end
  end
end
