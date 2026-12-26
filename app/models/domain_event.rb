# frozen_string_literal: true

# Something that happened, for the packages that want to know. The one it happened in does not call them: it
# publishes an event in its own transaction, so there is an event exactly when there is a change. Jobs pass it on.
# See docs/architecture.md, "Domain events".
class DomainEvent < ApplicationRecord
  KEPT_FOR = 30.days # the payload has names and addresses

  # Raised by a listener that needs something which is off for now. It gets the event again every minute.
  class TryLater < StandardError; end

  has_many :deliveries, class_name: 'DomainEventDelivery', dependent: :delete_all

  scope :waiting, -> { where(published_at: nil) }
  scope :unhandled, -> { where.missing(:deliveries) } # by any listener
  scope :old, -> { where(published_at: ..KEPT_FOR.ago) }

  class << self
    # Call it inside the transaction that makes the change.
    # @param name [String] One of config/initializers/domain_events.rb
    # @param payload [Hash] All that a listener needs, as it cannot look it up in the tables of another package
    # @raise [KeyError] for an unknown name
    def publish(name, payload)
      subscribers_of(name)
      create!(name: name, payload: payload, request_id: Logs.request_id)
      ActiveRecord.after_all_transactions_commit { relay_soon }
    end

    # Gives waiting events to their listeners, oldest first. Several can run at once: each skips what another holds.
    # When a job cannot be queued, all of them wait for the next time, and DomainEventDelivery sorts out repeats.
    # @return [Integer] how many
    def relay(limit)
      transaction do
        events = waiting.order(:id).limit(limit).lock('FOR UPDATE SKIP LOCKED').to_a
        events.each(&:enqueue_deliveries)
        where(id: events).update_all(published_at: Time.current) # rubocop:disable Rails/SkipsModelValidations -- none
        events.size
      end
    end

    def subscribers_of(name)
      Rails.configuration.x.domain_event_subscribers.fetch(name)
    end

    private

    # Without Redis the change still stands. The schedule relays the event later.
    def relay_soon
      RelayDomainEventsJob.perform_later
    rescue StandardError => e
      ErrorReport.call(e, 'The relay of domain events was not queued')
    end
  end

  # The jobs belong to the request that published the event, not to the one that happened to start the relay.
  def enqueue_deliveries
    Sidekiq::Context.with(request_id: request_id) do
      self.class.subscribers_of(name).each { |subscriber| DeliverDomainEventJob.perform_later(subscriber, self) }
    end
  end
end
