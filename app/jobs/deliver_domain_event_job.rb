# frozen_string_literal: true

# Hands one event to one listener. When that fails, Sidekiq tries again, later and later, for about three weeks. A
# listener that is only off for now gets it within a minute of being back.
class DeliverDomainEventJob < ApplicationJob
  queue_as :default

  retry_on DomainEvent::TryLater, wait: 1.minute, attempts: :unlimited

  def perform(subscriber, event)
    DomainEventDelivery.once(event, subscriber) { subscriber.constantize.handle(event) }
  end
end
