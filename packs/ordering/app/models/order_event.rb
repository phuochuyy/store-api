# frozen_string_literal: true

# One line of an order's history. RecordsOrderHistory writes them as things change, and they never change
# themselves. Without an actor, the app did it: a webhook or a job.
class OrderEvent < ApplicationRecord
  # Written for the shop. The customer is not told of a failed refund either (see Notifications::OrderUpdates).
  INTERNAL = %w[note refund_failed].freeze

  belongs_to :order
  belongs_to :actor, class_name: 'User', optional: true

  enum :event, %w[
    order_placed order_confirmed order_shipped order_delivered order_cancelled
    payment_started payment_completed payment_failed payment_cancelled
    refund_succeeded refund_failed
    return_requested return_approved return_rejected return_completed return_cancelled
    note
  ].index_by(&:itself)

  after_create_commit -> { Metrics::ShopEvents.record(event) }

  scope :for_customer, -> { where.not(event: INTERNAL) }

  def readonly?
    persisted?
  end
end
