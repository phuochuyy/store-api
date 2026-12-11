# frozen_string_literal: true

module Users
  # Updates the signed-in user's profile with the fields sent; the others keep their values.
  class ProfileUpdateService
    FIELDS = %i[name first_name last_name phone date_of_birth gender bio].freeze

    class << self
      def update_profile(user:, **profile_params)
        params = profile_params.slice(*FIELDS)
        error = date_of_birth_error(params[:date_of_birth])
        return { success: false, error: error } if error

        if user.update(params)
          { success: true, profile: ProfileDataService.profile_data(user) }
        else
          { success: false, error: 'Failed to update profile', details: user.errors.full_messages }
        end
      end

      private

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
