# frozen_string_literal: true

# Money given back on a payment (see Payments::RefundService). A payment can have several, up to its
# amount. A pending refund has no final answer from the gateway yet; its amount is held.
class Refund < ApplicationRecord
  include RecordsOrderHistory

  ORDER_EVENTS = { 'succeeded' => 'refund_succeeded', 'failed' => 'refund_failed' }.freeze

  belongs_to :payment
  has_one :credit_note, dependent: :restrict_with_error
  belongs_to :requested_by, class_name: 'User', optional: true

  validates :amount, numericality: { greater_than: 0 }
  validates :idempotency_key, presence: true

  enum :status, { pending: 'pending', succeeded: 'succeeded', failed: 'failed' }

  # What a DomainEvent says of it.
  def for_event
    slice(:id, :payment_id, :amount, :failure_reason)
  end

  private

  def order_of_history
    payment.order
  end

  def order_event_details
    { refund_id: id, payment_id: payment_id, amount: amount, currency: payment.currency }
  end
end
