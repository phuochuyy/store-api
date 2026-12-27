# frozen_string_literal: true

module Api
  module V1
    # An admin's own second factor. Being signed in is not enough: every action takes a code (otp_code).
    # It is set up while signing in: see AuthController#login.
    class TwoFactorController < Api::V1::BaseController
      before_action -> { authorize!(action_name, TwoFactor) }

      # POST /api/v1/auth/two_factor/recovery_codes
      def recovery_codes
        result = Auth::TwoFactorService.replace_recovery_codes(current_user, params[:otp_code])
        return render_failure(result) unless result[:success]

        render_success({ recovery_codes: result[:recovery_codes] }, 'The old recovery codes no longer work')
      end

      # POST /api/v1/auth/two_factor/reset
      def reset
        result = Auth::TwoFactorService.reset(current_user, params[:otp_code])
        return render_failure(result) unless result[:success]

        render_success(nil, 'Signed out. Set up two-factor sign-in again the next time you sign in')
      end

      private

      # 422 and not 401 for a wrong code: the token is good, so the client must not sign the admin out.
      def render_failure(result)
        render_error(result[:error], result[:reason] == :locked ? :too_many_requests : :unprocessable_content)
      end
    end
  end
end
