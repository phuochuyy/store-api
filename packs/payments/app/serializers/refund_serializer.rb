# frozen_string_literal: true

# The Refund schema of swagger/v1/components/schemas.yaml.
class RefundSerializer
  def initialize(refund)
    @refund = refund
  end

  def as_json(*)
    {
      id: @refund.id,
      payment_id: @refund.payment_id,
      amount: @refund.amount,
      status: @refund.status,
      processed_at: @refund.processed_at,
      created_at: @refund.created_at
    }
  end

  # The reason and the gateway's error are written for the shop, not for the customer.
  def as_admin_json
    as_json.merge(reason: @refund.reason, failure_reason: @refund.failure_reason)
  end
end
