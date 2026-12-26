# frozen_string_literal: true

# Error tracking, with GlitchTip or Sentry: both understand this client. Off without a DSN.
# See: https://docs.sentry.io/platforms/ruby/

Sentry.init do |config|
  config.dsn = ENV.fetch('SENTRY_DSN', nil)
  config.environment = Rails.env
  config.release = ENV.fetch('APP_VERSION', '1.0.0')
  config.app_dirs_pattern = /(app|config|lib|packs)/ # the lines of a stack trace that are ours
  config.breadcrumbs_logger = [:active_support_logger, :http_logger]

  # Mask passwords, tokens, emails... (the app's filter_parameters) in events and breadcrumbs, at
  # any depth. SentryScrubber lives in lib/, which is autoloaded, so it is looked up when an event
  # is sent rather than while initializers run.
  config.before_send = ->(event, hint) { SentryScrubber.scrub_event(event, hint) }
  config.before_breadcrumb = ->(breadcrumb, hint) { SentryScrubber.scrub_breadcrumb(breadcrumb, hint) }

  # Traces are the work of OpenTelemetry (lib/traces.rb), and GlitchTip has no sessions.
  config.trace_propagation_targets = []
  config.auto_session_tracking = false

  # Ignore certain exceptions
  config.excluded_exceptions += [
    'ActionController::RoutingError',
    'ActiveRecord::RecordNotFound'
  ]
end

Sentry.add_global_event_processor { |event, hint| ErrorContext.call(event, hint) }

Rails.logger.info 'Sentry DSN not configured, error tracking disabled' if ENV['SENTRY_DSN'].blank?
