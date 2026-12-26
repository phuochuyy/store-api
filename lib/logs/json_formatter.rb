# frozen_string_literal: true

module Logs
  class JsonFormatter < ::Logger::Formatter
    # @param message [Hash, Exception, Object] the keys of a hash become fields of the line
    def call(severity, time, _progname, message)
      line = { time: time.utc.iso8601(3), level: severity.downcase, **context, **fields(message) }
      "#{line.compact.transform_values { |value| value.is_a?(String) ? Logs.clean(value) : value }.to_json}\n"
    end

    private

    def context
      job = Sidekiq::Context.current
      {
        source: Sidekiq.server? ? 'sidekiq' : 'rails',
        request_id: Logs.request_id,
        trace_id: Traces.current_id,
        job: job[:class],
        jid: job[:jid],
        elapsed: job[:elapsed]
      }
    end

    def fields(message)
      case message
      when Hash then message.symbolize_keys
      when Exception then { message: message.full_message(highlight: false) }
      else { message: message.to_s }
      end
    end
  end
end
