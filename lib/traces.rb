# frozen_string_literal: true

require_relative 'traces/privacy_filter'

# What each request spent its time on (queries, Redis, other services, the jobs it started), sent
# with OpenTelemetry. Nothing is loaded or recorded without OTEL_EXPORTER_OTLP_ENDPOINT.
#
# The OTEL_* variables of the SDK work here too, such as OTEL_TRACES_SAMPLER.
module Traces
  # Prometheus and the health checks call these all day.
  IGNORED_PATHS = %w[/metrics /up /api/v1/health /health /health/all].freeze

  class << self
    def enabled?
      ENV['OTEL_EXPORTER_OTLP_ENDPOINT'].present?
    end

    # Called once, while Rails starts.
    def start
      load_gems
      exporting = processor
      OpenTelemetry::SDK.configure do |config|
        config.logger = Rails.logger
        config.service_name = Sidekiq.server? ? 'store-api-sidekiq' : 'store-api'
        config.service_version = ENV.fetch('APP_VERSION', '1.0.0')
        config.resource = resource
        config.add_span_processor(exporting)
        instrument(config)
      end
      at_exit { exporting.shutdown(timeout: 5) } # the last spans, but no long wait for a dead collector
    end

    # The id of the trace being recorded, if any.
    def current_id
      return unless recording?

      OpenTelemetry::Trace.current_span.context.hex_trace_id
    end

    # Finds the trace by something the rest of the system knows.
    def annotate(attributes)
      OpenTelemetry::Trace.current_span.add_attributes(attributes.compact) if recording?
    end

    # For an exception that is rescued, and that OpenTelemetry therefore does not see.
    def record_exception(exception)
      OpenTelemetry::Trace.current_span.record_exception(exception) if recording?
    end

    private

    def recording?
      defined?(OpenTelemetry::SDK) && OpenTelemetry::Trace.current_span.recording?
    end

    def load_gems
      %w[sdk exporter/otlp instrumentation/rack instrumentation/action_pack instrumentation/pg
         instrumentation/redis instrumentation/sidekiq instrumentation/net/http].each do |name|
        require "opentelemetry/#{name}"
      end
    end

    def resource
      OpenTelemetry::SDK::Resources::Resource.create('deployment.environment.name' => Rails.env.to_s)
    end

    def processor
      exporter = PrivacyFilter.new(OpenTelemetry::Exporter::OTLP::Exporter.new)
      OpenTelemetry::SDK::Trace::Export::BatchSpanProcessor.new(exporter)
    end

    # Rack before Action Pack, which would install it without options.
    def instrument(config)
      config.use 'OpenTelemetry::Instrumentation::Rack', { untraced_endpoints: IGNORED_PATHS.dup }
      config.use 'OpenTelemetry::Instrumentation::ActionPack'
      config.use 'OpenTelemetry::Instrumentation::PG'
      # Without this, each time Sidekiq looks for work would be a trace.
      config.use 'OpenTelemetry::Instrumentation::Redis', { trace_root_spans: false }
      # A job belongs to the trace of the request that started it.
      config.use 'OpenTelemetry::Instrumentation::Sidekiq', { span_naming: :job_class, propagation_style: :child }
      config.use 'OpenTelemetry::Instrumentation::Net::HTTP'
    end
  end
end
