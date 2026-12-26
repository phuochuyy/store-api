Rails.application.configure do
  config.enable_reloading = false
  config.eager_load = true
  config.consider_all_requests_local = false
  config.logger = JsonLog.logger($stdout)
  config.log_level = ENV.fetch('RAILS_LOG_LEVEL', 'info')
  config.active_record.dump_schema_after_migration = false

  # The same settings as in the store. Without a server, emails are dropped.
  config.action_mailer.perform_deliveries = ENV['SMTP_ADDRESS'].present?
  config.action_mailer.delivery_method = :smtp
  config.action_mailer.smtp_settings = {
    address: ENV.fetch('SMTP_ADDRESS', nil),
    port: ENV.fetch('SMTP_PORT', 587).to_i,
    domain: ENV.fetch('SMTP_DOMAIN') { ENV.fetch('HOST', nil) },
    user_name: ENV.fetch('SMTP_USERNAME', nil),
    password: ENV.fetch('SMTP_PASSWORD', nil),
    authentication: (:plain if ENV['SMTP_USERNAME'].present?),
    enable_starttls: true,
    open_timeout: 5,
    read_timeout: 10
  }.compact
end
