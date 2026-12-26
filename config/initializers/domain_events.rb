# Who hears of what. DomainEvent passes each event to the `handle` method of these classes.
#
# The notification service has to know an event before the store publishes it: add it there first, with an example in
# services/notifications/contract/events.json.
notifications = %w[Notifications::Service]

Rails.application.config.x.domain_event_subscribers = {
  'order_placed' => notifications, 'order_paid' => notifications, 'order_confirmed' => notifications,
  'order_shipped' => notifications, 'order_delivered' => notifications, 'order_cancelled' => notifications,
  'refund_succeeded' => notifications, 'refund_failed' => notifications,
  'return_approved' => notifications, 'return_rejected' => notifications, 'return_completed' => notifications,
  'review_approved' => notifications, 'review_rejected' => notifications,
  'stock_alert_raised' => notifications, 'cart_left' => notifications
}.freeze
