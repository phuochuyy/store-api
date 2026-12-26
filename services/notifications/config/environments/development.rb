require 'active_support/core_ext/numeric/bytes'

Rails.application.configure do
  config.enable_reloading = true
  config.eager_load = false
  config.consider_all_requests_local = true
  config.logger = JsonLog.logger(Rails.root.join('log/notifications.jsonl'), 1, 50.megabytes)
  config.log_level = :info
  config.active_record.migration_error = :page_load
  config.action_mailer.delivery_method = :letter_opener
end
