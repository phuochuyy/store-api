# What one user is told in the app. The store knows the user; here it is a number.
class Notification < ApplicationRecord
  TYPES = %w[
    order_update order_placed order_confirmed order_shipped order_delivered order_cancelled
    order_confirmed_admin order_shipped_admin order_delivered_admin order_cancelled_admin
    payment_update payment_received order_refunded refund_failed_admin
    return_approved return_rejected return_completed review_approved review_rejected
    stock_alert system_alert promotion price_drop product_available
    cart_reminder wishlist_reminder order_reminder password_reset_success account_deactivated
  ].freeze

  validates :notification_type, inclusion: { in: TYPES }
  validates :title, presence: true, length: { maximum: 255 }
  validates :message, presence: true, length: { maximum: 1000 }

  scope :unread, -> { where(read: false) }

  before_create { self.sent_at ||= Time.current }

  def as_json(*)
    times = %i[read_at sent_at created_at updated_at].index_with { |name| public_send(name)&.iso8601 }
    { id: id, notification_type: notification_type, title: title, message: message, read: read,
      metadata: metadata, **times }
  end
end
