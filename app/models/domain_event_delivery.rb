# frozen_string_literal: true

# Which listener has handled which event.
class DomainEventDelivery < ApplicationRecord
  belongs_to :domain_event

  # Runs the block unless this listener has handled the event before, and undoes both when it raises.
  def self.once(event, subscriber)
    row = { domain_event_id: event.id, subscriber: subscriber }
    transaction do
      # Two at once: the second waits here for the first, then finds its row.
      added = insert(row, unique_by: row.keys) # rubocop:disable Rails/SkipsModelValidations -- none
      yield if added.any?
    end
  end
end
