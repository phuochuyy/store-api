# frozen_string_literal: true

Rails.application.config.middleware.insert_after ActionDispatch::RequestId, Logs::RequestMiddleware

Sidekiq.default_configuration[:logged_job_attributes] |= ['request_id']
Sidekiq.configure_client { |config| config.client_middleware.add(Logs::JobMiddleware) }
Sidekiq.configure_server do |config|
  config.client_middleware.add(Logs::JobMiddleware)
  config.error_handlers.delete(Sidekiq::Config::ERROR_HANDLER)
  config.error_handlers << Logs::JobErrorHandler
end

if Rails.env.production?
  Sidekiq.configure_server { |config| config.logger = Rails.logger }
elsif Rails.env.development?
  # People read development.log and the terminal; this copy is for Loki.
  json_log = Logs.json_logger(Rails.root.join('log/store_api.jsonl'), 1, 50.megabytes)

  Rails.application.config.lograge.keep_original_rails_log = true
  Rails.application.config.lograge.logger = json_log

  if Sidekiq.server?
    # Rails.logger writes to Sidekiq's logger as well, so its lines arrive here too.
    Sidekiq.configure_server do |config|
      config.logger = ActiveSupport::BroadcastLogger.new(config.logger, json_log)
    end
  else
    Rails.logger.broadcast_to(json_log)
  end
end
