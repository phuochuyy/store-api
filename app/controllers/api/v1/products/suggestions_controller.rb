# frozen_string_literal: true

module Api
  module V1
    module Products
      class SuggestionsController < Api::V1::BaseController
        skip_before_action :authenticate_user!
        reads_from_replica

        # GET /api/v1/products/suggestions?search=ip
        # The same for everybody, admins included, so browsers and proxies may keep it for a moment.
        def index
          expires_in 1.minute, public: true
          render_success(Search::Suggestions.for(params[:search]), 'Suggestions retrieved successfully')
        end
      end
    end
  end
end
