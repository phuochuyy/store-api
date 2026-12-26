# frozen_string_literal: true

module Logs
  # Sidekiq client middleware: a job keeps the id of the request it comes from. Sidekiq puts it in
  # the context of the running job, because it is one of the `logged_job_attributes`.
  class JobMiddleware
    include Sidekiq::ClientMiddleware

    def call(_job_class, job, _queue, _redis_pool)
      job['request_id'] ||= Logs.request_id if Logs.request_id
      yield
    end
  end
end
