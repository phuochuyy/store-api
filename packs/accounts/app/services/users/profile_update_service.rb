# frozen_string_literal: true

module Users
  # Updates the signed-in user's profile with the fields sent; the others keep their values.
  class ProfileUpdateService
    FIELDS = %i[name first_name last_name phone date_of_birth gender bio email_notifications_enabled].freeze

    class << self
      def update_profile(user:, **profile_params)
        params = profile_params.slice(*FIELDS)
        error = date_of_birth_error(params[:date_of_birth]) || email_notifications_error(params)
        return { success: false, error: error } if error

        if params.key?(:email_notifications_enabled)
          params[:preferences] = preferences_with_email(user, params.delete(:email_notifications_enabled))
        end

        if user.update(params)
          { success: true, profile: ProfileDataService.profile_data(user) }
        else
          { success: false, error: 'Failed to update profile', details: user.errors.full_messages }
        end
      end

      private

      def email_notifications_error(params)
        return if [true, false, nil].include?(params[:email_notifications_enabled])

        'email_notifications_enabled must be true or false'
      end

      def preferences_with_email(user, enabled)
        user.preferences.to_h.deep_merge('notifications' => { 'email' => enabled || false })
      end

      def date_of_birth_error(value)
        return if value.blank?

        date = Date.iso8601(value.to_s)
        return 'Date of birth cannot be in the future' if date > Date.current

        'You must be at least 13 years old' if date > 13.years.ago.to_date
      rescue Date::Error
        'Invalid date format (YYYY-MM-DD)'
      end
    end
  end
end
