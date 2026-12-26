# frozen_string_literal: true

# The OrderEvent schema of swagger/v1/components/schemas.yaml.
class OrderEventSerializer
  def initialize(event)
    @event = event
  end

  def as_json(*)
    {
      id: @event.id,
      event: @event.event,
      from_state: @event.from_state,
      to_state: @event.to_state,
      details: @event.details,
      created_at: @event.created_at
    }
  end

  # Who did it is for the shop only.
  def as_admin_json
    as_json.merge(actor: @event.actor && { id: @event.actor.id, name: @event.actor.name })
  end
end
