# frozen_string_literal: true

# Money given back on a payment (see Payments::RefundService). A payment can have several, up to its
# amount. A pending refund was sent to the gateway without a clear answer yet; its amount is held.
class Refund < ApplicationRecord
  belongs_to :payment
  belongs_to :requested_by, class_name: 'User', optional: true

  validates :amount, numericality: { greater_than: 0 }
  validates :idempotency_key, presence: true

  enum :status, { pending: 'pending', succeeded: 'succeeded', failed: 'failed' }
end
