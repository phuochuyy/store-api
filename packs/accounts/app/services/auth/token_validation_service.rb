# frozen_string_literal: true

module Auth
  class TokenValidationService
    class << self
      # @raise [Auth::Jwt::RevokedTokens::Unavailable] The token may be good: a client that heard otherwise
      #   would make the customer sign in again
      def authenticate(token)
        return { success: false, error: 'Token is blank' } if token.blank?

        result = Auth::Jwt::DecodeService.validate_token(token)
        return { success: false, error: result[:error] } unless result[:valid]

        { success: true, user: result[:user] }
      rescue Auth::Jwt::RevokedTokens::Unavailable
        raise
      rescue StandardError => e
        ErrorReport.call(e, 'Token validation error')
        { success: false, error: 'Authentication failed' }
      end

      # @return [User, nil] nil also while tokens cannot be checked
      def identify(token)
        authenticate(token)[:user]
      rescue Auth::Jwt::RevokedTokens::Unavailable => e
        ErrorReport.call(e, 'Tokens cannot be checked')
        nil
      end

      # +resource+ may be a record, a model class (e.g. `ProductVariant` for :create) or a
      # symbol naming a policy without a model (e.g. `:statistics`).
      # Fails closed: a missing policy or an error inside a policy denies access.
      def authorize(user, resource, action)
        return { success: false, error: 'User not authenticated' } unless user

        policy_class = policy_class_for(resource)
        return { success: false, error: 'Authorization policy not found' } unless policy_class

        policy = policy_class.new(user, resource)
        if policy.public_send("#{action}?")
          { success: true }
        else
          { success: false, error: policy.denial_message(action) }
        end
      rescue StandardError => e
        ErrorReport.call(e, 'Authorization error')
        { success: false, error: 'Authorization failed' }
      end

      private

      # Only a missing constant means "no policy". Rescuing NameError here would also swallow
      # NoMethodError (a NameError subclass) raised by bugs inside a policy.
      # A symbol names a policy without a model (`:statistics` -> StatisticsPolicy).
      def policy_class_for(resource)
        name = case resource
               when Symbol then resource.to_s.camelize
               when Class then resource.name
               else resource.class.name
               end
        "#{name}Policy".safe_constantize
      end
    end
  end
end
