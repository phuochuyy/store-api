# frozen_string_literal: true

module Api
  module V1
    # Passes the request on to the notification service, for the user who is signed in.
    class NotificationsController < Api::V1::BaseController
      before_action :authenticate_user!

      rescue_from ::Notifications::Service::Unavailable, with: :unavailable
      rescue_from ::Notifications::Service::Refused do |error|
        ErrorReport.call(error, 'The notification service refused a request')
        unavailable
      end

      FILTERS = %w[page per_page notification_type read start_date end_date].freeze

      def index
        pass_on :get, query: request.query_parameters.slice(*FILTERS)
      end

      def show
        pass_on :get, one
      end

      def update
        fields = params.expect(notification: [:notification_type, :title, :message, { metadata: {} }])
        pass_on :patch, one, body: { notification: fields }
      end

      def destroy
        pass_on :delete, one
      end

      def mark_read
        pass_on :post, "#{one}/mark_read"
      end

      def mark_all_read
        pass_on :post, '/mark_all_read'
      end

      private

      # The service believes whatever user is in the path, so nothing else of the request may get into it.
      def one
        "/#{params[:id].to_i}"
      end

      def pass_on(verb, path = '', **)
        answer = ::Notifications::Service.call(verb, "/users/#{current_user.id}/notifications#{path}", **)
        render json: with_user(answer.body), status: answer.status
      end

      # The service does not know the names of its users.
      def with_user(body)
        data = body['data'] || {}
        user = current_user.slice(:id, :name, :email)
        [data['notification'], *data['notifications']].compact.each { |notification| notification['user'] = user }
        body
      end

      def unavailable
        render_error('Notifications are not available right now. Please try again later.', :service_unavailable)
      end
    end
  end
end
