# frozen_string_literal: true

# For an exception that nobody expected and that is rescued to give the client an answer. Without
# this, only the log would know: Sentry and the trace see the exceptions that are not rescued.
module ErrorReport
  class << self
    # @param doing [String] What failed, for the log
    def call(exception, doing)
      Rails.logger.error("#{doing}: #{exception.class}: #{exception.message}\n#{exception.backtrace&.join("\n")}")
      Traces.record_exception(exception)
      Sentry.capture_exception(exception)
    end

    # What a service returns when it rescues any exception. The client only learns what it can
    # correct: the message of any other exception can hold SQL or the address of a server.
    # @return [Hash] { success: false, error: } and, for invalid or missing records, details:
    def answer(exception, error)
      case exception
      when ActiveRecord::RecordInvalid
        { success: false, error: error, details: exception.record.errors.full_messages }
      when ActiveRecord::RecordNotFound
        { success: false, error: error, details: ["#{exception.model || 'Record'} not found"] }
      else
        call(exception, error)
        { success: false, error: error }
      end
    end
  end
end
