# Who hears of what. DomainEvent passes each event to the `handle` method of these classes.
updates = %w[Notifications::OrderUpdates]

Rails.application.config.x.domain_event_subscribers = {
  'order_placed' => updates, 'order_paid' => updates, 'order_confirmed' => updates, 'order_shipped' => updates,
  'order_delivered' => updates, 'order_cancelled' => updates,
  'refund_succeeded' => updates, 'refund_failed' => updates,
  'return_approved' => updates, 'return_rejected' => updates, 'return_completed' => updates
}.freeze
