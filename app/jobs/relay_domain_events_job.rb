# frozen_string_literal: true

# Runs after each event, and every minute for those left behind while Redis was down.
class RelayDomainEventsJob < ApplicationJob
  BATCH = 100

  queue_as :default

  def perform
    nil while DomainEvent.relay(BATCH) == BATCH
  end
end
