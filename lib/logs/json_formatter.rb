# frozen_string_literal: true

module Logs
  class JsonFormatter < ::Logger::Formatter
    # Also as it looks in a URL. Exceptions of the mail server and the database quote addresses.
    EMAIL = /[\w.+-]{1,64}(?:@|%40)[\w-]{1,63}(?:\.[\w-]{1,63})+/i

    # @param message [Hash, Exception, Object] the keys of a hash become fields of the line
    def call(severity, time, _progname, message)
      line = { time: time.utc.iso8601(3), level: severity.downcase, **context, **fields(message) }
      "#{line.compact.transform_values { |value| clean(value) }.to_json}\n"
    end

    private

    def context
      job = Sidekiq::Context.current
      {
        source: Sidekiq.server? ? 'sidekiq' : 'rails',
        request_id: Logs.request_id,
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

    # A line that is not valid UTF-8 would raise here, in the middle of a request.
    def clean(value)
      return value unless value.is_a?(String)

      value.dup.force_encoding(Encoding::UTF_8).scrub.gsub(EMAIL, '[email]')
    end
  end
end
