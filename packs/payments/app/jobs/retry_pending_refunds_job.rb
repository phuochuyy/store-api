# frozen_string_literal: true

# Delivers the refunds the gateway has not settled: it did not answer, the app stopped before asking,
# or it accepted the refund and needs more time. Asking again never pays twice.
class RetryPendingRefundsJob < ApplicationJob
  queue_as :default

  GRACE_PERIOD = 5.minutes # the request that recorded the refund may still be delivering it

  def perform
    Refund.pending.where(created_at: ..GRACE_PERIOD.ago).find_each do |refund|
      Payments::RefundService.deliver(refund)
    end
  end
end
