# frozen_string_literal: true

# Added to every event for Sentry or GlitchTip: what to look for in the logs and the traces, and who
# was signed in. Runs in the thread of the request or the job, where these are still known.
module ErrorContext
  def self.call(event, _hint)
    event.tags = { request_id: Logs.request_id, trace_id: Traces.current_id }.compact.merge(event.tags)
    event.user = { id: Current.user.id } if Current.user
    event
  end
end
