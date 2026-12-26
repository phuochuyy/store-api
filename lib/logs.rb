# frozen_string_literal: true

require 'sidekiq'
require_relative 'logs/context'
require_relative 'logs/job_error_handler'
require_relative 'logs/job_middleware'
require_relative 'logs/json_formatter'
require_relative 'logs/request_middleware'

# Every line of the log as one JSON object that names the request it belongs to, also in the jobs
# that request started. The logger is built before Rails can autoload, so these files are required.
module Logs
  # Also as it looks in a URL. Exceptions of the mail server and the database quote addresses.
  EMAIL = /[\w.+-]{1,64}(?:@|%40)[\w-]{1,63}(?:\.[\w-]{1,63})+/i

  class << self
    # @param options [Array] what Logger.new takes after the file, to rotate it
    def json_logger(target, *options, level: :info)
      ActiveSupport::Logger.new(target, *options, level: level, formatter: JsonFormatter.new)
    end

    # Of the request being answered, or of the one that started the running job.
    def request_id
      Context.request_id || Sidekiq::Context.current[:request_id]
    end

    # Hides email addresses. Text that is not valid UTF-8 would raise in the middle of a request.
    def clean(text)
      text.dup.force_encoding(Encoding::UTF_8).scrub.gsub(EMAIL, '[email]')
    end
  end
end
