# frozen_string_literal: true

# Adds a line to the order's history when the record is created or its status changes, in the same
# transaction. ORDER_EVENTS in the model names the event of each status; a status without one is not recorded.
module RecordsOrderHistory
  extend ActiveSupport::Concern

  included do
    after_create -> { record_order_event(nil) }
    after_update -> { record_order_event(status_before_last_save) }, if: :saved_change_to_status?
  end

  private

  def record_order_event(from)
    event = order_event(from)
    return unless event

    OrderEvent.create!(order: order_of_history, actor: Current.user, event: event, from_state: from, to_state: status,
                       details: order_event_details.compact_blank)
  end

  def order_event(_from)
    self.class::ORDER_EVENTS[status]
  end

  def order_of_history
    order
  end
end
