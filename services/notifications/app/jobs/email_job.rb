# Tries for a day and a half. After that the job stays in solid_queue_failed_executions.
class EmailJob < ActionMailer::MailDeliveryJob
  retry_on StandardError, wait: :polynomially_longer, attempts: 15

  # The log names the request in the store that led to the email.
  before_perform { |job| JsonLog::Context.request_id = job.arguments.last[:args].first.request_id }
end
