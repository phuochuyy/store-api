module Metrics
  # The requests this process has answered. They are counted in memory: Prometheus adds the processes up, and
  # understands that a count starts again when one restarts.
  class Requests
    # Seconds. 0.3 is the target for 95 % of the requests.
    BUCKETS = [0.01, 0.025, 0.05, 0.1, 0.2, 0.3, 0.5, 1, 2.5, 5, 10].freeze
    # Asked for by machines all the time.
    IGNORED = %w[metrics#show health#index ok_computer/ok_computer#show ok_computer/ok_computer#index].freeze

    class << self
      def registry
        @registry ||= Prometheus::Client::Registry.new
      end

      # event is a process_action.action_controller notification.
      def record(event)
        payload = event.payload
        action = action_name(payload)
        return if IGNORED.include?(action)

        duration.observe(event.duration / 1000.0, labels: { action: action, status: status(payload) })
        database_time.increment(by: payload[:db_runtime].to_f / 1000, labels: { action: action })
      end

      # A request Rack::Attack refused. It never reaches a controller.
      def record_throttled(limit)
        throttled.increment(labels: { limit: limit })
      end

      private

      # "products/products#show", without the id a path would have: each value is stored apart.
      def action_name(payload)
        controller = payload[:controller].underscore.delete_prefix('api/v1/').delete_suffix('_controller')
        "#{controller}##{payload[:action]}"
      end

      def status(payload)
        return payload[:status] if payload[:status]

        ActionDispatch::ExceptionWrapper.status_code_for_exception(payload[:exception].first)
      end

      def duration
        metric(:histogram, :http_request_duration_seconds, 'Time to answer a request', %i[action status],
               buckets: BUCKETS)
      end

      def database_time
        metric(:counter, :http_request_database_seconds_total, 'Part of that time spent in the database', %i[action])
      end

      def throttled
        metric(:counter, :http_requests_throttled_total, 'Requests refused by a rate limit', %i[limit])
      end

      def metric(type, name, docstring, labels, **)
        LOCK.synchronize do
          registry.get(name) || registry.public_send(type, name, docstring: docstring, labels: labels, **)
        end
      end
    end

    LOCK = Mutex.new
    private_constant :LOCK
  end
end
