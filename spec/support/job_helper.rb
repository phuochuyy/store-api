module JobHelper
  include ActiveJob::TestHelper

  # Runs the jobs that wait, and those they start: an event is relayed, then delivered, then an email is sent.
  def run_jobs
    perform_enqueued_jobs while enqueued_jobs.any?
  end
end
