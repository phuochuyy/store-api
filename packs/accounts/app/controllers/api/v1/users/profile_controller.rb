# frozen_string_literal: true

module Api
  module V1
    module Users
      # The signed-in user's profile and avatar. Every action answers { profile: ... }.
      class ProfileController < Api::V1::BaseController
        before_action :authenticate_user!

        # GET /api/v1/users/profile
        def show
          render_profile('Profile retrieved successfully')
        end

        # PUT/PATCH /api/v1/users/profile: changes only the fields sent.
        def update
          result = ::Users::ProfileUpdateService.update_profile(user: current_user,
                                                                **profile_params.to_h.symbolize_keys)
          return render_profile('Profile updated successfully') if result[:success]

          render_error(result[:error], :unprocessable_content, result[:details])
        end

        # POST /api/v1/users/profile/avatar (multipart, param: avatar)
        def upload_avatar
          result = ::Users::ProfileAvatarService.upload_avatar(user: current_user, avatar_file: params[:avatar])
          return render_profile('Avatar uploaded successfully') if result[:success]

          render_error(result[:error], :unprocessable_content)
        end

        # DELETE /api/v1/users/profile/avatar
        def remove_avatar
          result = ::Users::ProfileAvatarService.delete_avatar(current_user)
          return render_profile('Avatar removed successfully') if result[:success]

          render_error(result[:error], :unprocessable_content)
        end

        private

        def render_profile(message)
          render_success({ profile: ::Users::ProfileDataService.profile_data(current_user.reload) }, message)
        end

        def profile_params
          params.expect(profile: ::Users::ProfileUpdateService::FIELDS)
        end
      end
    end
  end
end
