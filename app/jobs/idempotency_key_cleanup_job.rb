# frozen_string_literal: true

class IdempotencyKeyCleanupJob < ApplicationJob
  queue_as :default

  def perform
    deleted = IdempotencyKey.expired.delete_all
    Rails.logger.info "Deleted #{deleted} expired idempotency keys"
  end
end
