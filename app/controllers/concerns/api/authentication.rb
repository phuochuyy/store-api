# frozen_string_literal: true

module Api
  # Authentication concern: before_action authenticate_user!, set @current_user from JWT (Authorization: Bearer).
  module Authentication
    extend ActiveSupport::Concern

    included do
      before_action :authenticate_user!
      rescue_from 'Auth::Jwt::RevokedTokens::Unavailable', with: :cannot_authenticate
    end

    class_methods do
      # Opens these actions to people who are not signed in. current_user is nil for them, and only for them.
      def allow_guests(only:)
        skip_before_action :authenticate_user!, only: only
        before_action :identify_user, only: only
      end
    end

    private

    # Extract token from header, call TokenValidationService.authenticate; render 401 if missing/invalid; set @current_user.
    def authenticate_user!
      token = extract_token
      return render_error('Token missing', :unauthorized) unless token

      result = Auth::TokenValidationService.authenticate(token)
      return render_error(result[:error], :unauthorized) unless result[:success]

      @current_user = Current.user = result[:user]
    end

    # Who is asking, when they send a valid token. Anybody else is a guest, also while tokens cannot be checked:
    # the shop stays open.
    def identify_user
      token = extract_token
      result = Auth::TokenValidationService.authenticate(token) if token
      @current_user = Current.user = result[:user] if result&.dig(:success)
    rescue Auth::Jwt::RevokedTokens::Unavailable => e
      ErrorReport.call(e, 'Tokens cannot be checked')
    end

    def cannot_authenticate(exception)
      ErrorReport.call(exception, 'Tokens cannot be checked')
      render_error('Signing in is not available right now. Please try again later.', :service_unavailable)
    end

    def current_user
      @current_user
    end

    def extract_token
      auth_header = request.headers['Authorization']
      return nil unless auth_header

      parts = auth_header.split
      return nil unless parts.length == 2
      return nil unless parts.first.downcase == 'bearer'

      parts.last
    end
  end
end
