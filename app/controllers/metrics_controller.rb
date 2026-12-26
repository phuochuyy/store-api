# What Prometheus reads (lib/metrics). The numbers tell how the shop does, so in production they need the token of
# METRICS_TOKEN, and without one the page does not exist.
class MetricsController < ActionController::API
  include ActionController::HttpAuthentication::Token::ControllerMethods

  before_action :check_token

  def show
    text = Prometheus::Client::Formats::Text
    registries = [Metrics::Requests.registry, Metrics::Snapshot.new.registry]

    render plain: registries.map { |registry| text.marshal(registry) }.join, content_type: text::CONTENT_TYPE
  end

  private

  def check_token
    expected = ENV['METRICS_TOKEN'].presence
    return if expected.nil? && Rails.env.local?
    return head(:not_found) unless expected

    authenticate_or_request_with_http_token do |token, _options|
      ActiveSupport::SecurityUtils.secure_compare(token, expected)
    end
  end
end
