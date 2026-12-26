# Something that happened in the store. Kept to recognise one that arrives twice, and for the emails, which are
# written from it.
class Event < ApplicationRecord
  KEPT_FOR = 30.days # as in the store: the payload has names and addresses

  scope :old, -> { where(created_at: ..KEPT_FOR.ago) }

  # Saves the event and all that follows from it, or nothing. Two at once: the second waits here for the first.
  def self.receive(**attributes)
    transaction { Announcer.announce(create!(attributes)) }
  rescue ActiveRecord::RecordNotUnique
    logger.info("Event #{attributes[:uuid]} had arrived before")
  end

  def data
    @data ||= payload.deep_symbolize_keys
  end
end
