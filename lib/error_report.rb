# frozen_string_literal: true

# For an exception that nobody expected and that is rescued to give the client an answer. Without
# this, only the log would know: Sentry and the trace see the exceptions that are not rescued.
module ErrorReport
  # @param doing [String] What failed, for the log
  def self.call(exception, doing)
    Rails.logger.error("#{doing}: #{exception.class}: #{exception.message}\n#{exception.backtrace&.join("\n")}")
    Traces.record_exception(exception)
    Sentry.capture_exception(exception)
  end
end
