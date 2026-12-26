# The log as JSON lines, in the form of the store's (lib/logs there), so that Loki shows both under one request id.
module JsonLog
  EMAIL = /[\w.+-]{1,64}(?:@|%40)[\w-]{1,63}(?:\.[\w-]{1,63})+/i

  class Context < ActiveSupport::CurrentAttributes
    attribute :request_id
  end

  class Formatter < ::Logger::Formatter
    def call(severity, time, _progname, message)
      fields = message.is_a?(Hash) ? message : { message: text(message) }
      line = { time: time.utc.iso8601(3), level: severity.downcase, source: 'notifications',
               request_id: Context.request_id, **fields }
      "#{line.compact.transform_values { |value| value.is_a?(String) ? clean(value) : value }.to_json}\n"
    end

    private

    def text(message)
      message.is_a?(Exception) ? message.full_message(highlight: false) : message.to_s
    end

    def clean(value)
      value.dup.force_encoding(Encoding::UTF_8).scrub.gsub(EMAIL, '[email]')
    end
  end

  def self.logger(target, *options)
    ActiveSupport::Logger.new(target, *options, formatter: Formatter.new)
  end
end
