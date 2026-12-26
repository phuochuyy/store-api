# Only the store may call: it has already checked who the user is.
class ApplicationController < ActionController::API
  include ActionController::HttpAuthentication::Token::ControllerMethods

  before_action { JsonLog::Context.request_id = request.request_id }
  before_action :authenticate

  # The store keeps the event and tries again.
  rescue_from ActiveRecord::ConnectionNotEstablished do |error|
    logger.error(error)
    head :service_unavailable
  end

  private

  def authenticate
    authenticate_or_request_with_http_token do |token, _options|
      ActiveSupport::SecurityUtils.secure_compare(token, Rails.configuration.x.token)
    end
  end
end
