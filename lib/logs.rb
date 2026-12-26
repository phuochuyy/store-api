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
  class << self
    # @param options [Array] what Logger.new takes after the file, to rotate it
    def json_logger(target, *options, level: :info)
      ActiveSupport::Logger.new(target, *options, level: level, formatter: JsonFormatter.new)
    end

    # Of the request being answered, or of the one that started the running job.
    def request_id
      Context.request_id || Sidekiq::Context.current[:request_id]
    end
  end
end
