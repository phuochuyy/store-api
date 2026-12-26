# frozen_string_literal: true

class DomainEventCleanupJob < ApplicationJob
  queue_as :default

  def perform
    deleted = DomainEvent.old.delete_all
    Rails.logger.info "Deleted #{deleted} old domain events"
  end
end
