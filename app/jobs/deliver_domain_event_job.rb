# frozen_string_literal: true

# Hands one event to one listener. When that fails, Sidekiq tries again, later and later, for about three weeks.
class DeliverDomainEventJob < ApplicationJob
  queue_as :default

  def perform(subscriber, event)
    DomainEventDelivery.once(event, subscriber) { subscriber.constantize.handle(event) }
  end
end
