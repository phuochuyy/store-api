# frozen_string_literal: true

# One line per request, with its fields; Logs::JsonFormatter adds the time and the request id.
Rails.application.configure do
  config.lograge.enabled = true
  config.lograge.formatter = Lograge::Formatters::Raw.new

  config.lograge.custom_payload do |controller|
    {
      user_id: controller.respond_to?(:current_user) ? controller.current_user&.id : nil,
      ip: controller.request.remote_ip,
      user_agent: controller.request.user_agent
    }.compact
  end

  # Don't log health checks and the scrapes of Prometheus
  config.lograge.ignore_actions = [
    'Api::V1::HealthController#index',
    'OkComputer::OkComputerController#index',
    'MetricsController#show'
  ]
end

# "Rendered ActiveModel::Serializer::Null with Hash", once per response
ActiveSupport::Notifications.unsubscribe(ActiveModelSerializers::Logging::RENDER_EVENT)
