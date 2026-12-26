# frozen_string_literal: true

module Users
  # The signed-in user's profile, as the profile endpoints answer it.
  class ProfileDataService
    class << self
      def profile_data(user)
        {
          id: user.id,
          email: user.email,
          first_name: user.first_name,
          last_name: user.last_name,
          display_name: user.display_name,
          phone: user.phone,
          date_of_birth: user.date_of_birth,
          gender: user.gender,
          bio: user.bio,
          avatar_url: (if user.avatar.attached?
                         Rails.application.routes.url_helpers.rails_blob_url(user.avatar,
                                                                             only_path: true)
                       end),
          preferences: extract_preferences(user),
          addresses: extract_addresses(user),
          created_at: user.created_at,
          updated_at: user.updated_at
        }
      end

      private

      def extract_preferences(user)
        {
          email_notifications_enabled: user.email_notifications_enabled?,
          sms_notifications_enabled: user.sms_notifications_enabled?,
          push_notifications_enabled: user.push_notifications_enabled?,
          preferences: user.preferences || {}
        }
      end

      def extract_addresses(user)
        user.user_addresses.map do |address|
          {
            id: address.id,
            address_type: address.address_type,
            full_name: address.full_name,
            address_line1: address.address_line1,
            address_line2: address.address_line2,
            city: address.city,
            state: address.state,
            postal_code: address.postal_code,
            country: address.country,
            phone: address.phone,
            is_default: address.is_default
          }
        end
      end
    end
  end
end
