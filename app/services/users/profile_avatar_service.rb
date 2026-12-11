# frozen_string_literal: true

module Users
  # Attaches or removes the signed-in user's avatar (Active Storage).
  class ProfileAvatarService
    ALLOWED_TYPES = %w[image/jpeg image/png image/gif image/webp].freeze
    MAX_SIZE = 5.megabytes

    class << self
      def upload_avatar(user:, avatar_file:)
        error = avatar_file_error(avatar_file)
        return { success: false, error: error } if error

        user.avatar.attach(avatar_file)
        { success: true }
      end

      def delete_avatar(user)
        return { success: false, error: 'No avatar to remove' } unless user.avatar.attached?

        user.avatar.purge
        { success: true }
      end

      private

      def avatar_file_error(file)
        return 'Avatar file is required' unless file.respond_to?(:content_type) && file.respond_to?(:size)
        return 'Avatar file is too large (max 5MB)' if file.size > MAX_SIZE

        'Invalid file type. Only JPEG, PNG, GIF, and WebP are allowed' unless ALLOWED_TYPES.include?(file.content_type)
      end
    end
  end
end
