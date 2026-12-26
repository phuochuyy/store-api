# frozen_string_literal: true

module Payments
  # Gives money back when a paid order is cancelled or a return is completed. Online payments are
  # refunded through their gateway. Offline ones (cash on delivery, bank transfer) have no gateway,
  # so money already collected is left to be refunded by hand, and the caller is told so.
  #
  # It takes two steps, because a gateway must not be called inside a transaction: a prepare_ method
  # records what to do inside the caller's transaction, and .finish does it once that has committed.
  class OrderRefundService
    class RefundError < StandardError; end

    MANUAL_REFUND_NOTE = 'refund by hand: the payment was collected offline'
    REFUND_NOTES = {
      'pending' => 'the refund is on its way',
      'failed' => 'the refund did not go through and must be sent again by an administrator'
    }.freeze

    Settlement = Data.define(:withdrawn, :refunds, :manual) do
      def initialize(withdrawn: [], refunds: [], manual: false) = super
    end

    class << self
      # Withdraws the payments that did not go through and refunds what is left of the online ones that did.
      # @return [Settlement]
      # @raise [RefundError]
      def prepare_cancellation(order)
        open_online = order.payments.open_online.to_a
        (open_online | order.payments.pending.to_a).each do |payment|
          payment.mark_as_cancelled!(reason: 'Order cancelled')
        end

        collected = order.payments.collected.to_a
        refunds = collected.select(&:can_be_refunded?).map do |payment|
          record!(payment, payment.refundable_amount, key: 'order-cancelled', reason: 'Order cancelled')
        end
        Settlement.new(withdrawn: open_online, refunds: refunds, manual: collected.any?(&:offline?))
      end

      # The return's amount goes back on the order's latest payment with money left to refund.
      # @return [Settlement]
      # @raise [RefundError]
      def prepare_return(return_request)
        amount = return_request.refund_amount.to_d
        payment = return_request.order.payments.collected.order(:created_at).last
        # Without a payment, nothing was paid or all of it went back already.
        return Settlement.new if amount <= 0 || payment.nil?
        return Settlement.new(manual: true) if payment.offline?

        refund = record!(payment, amount, key: "return-#{return_request.id}", reason: "Return ##{return_request.id}")
        Settlement.new(refunds: [refund])
      end

      # Calls the gateways. Nothing here undoes the cancellation or the return: a refund without an answer
      # is sent again later, and a declined one can be sent again with POST /payments/:id/refund.
      # @return [String, nil] What the user should know about the money
      def finish(settlement)
        settlement.withdrawn.each { |payment| Gateways.cancel(payment) }
        settlement.refunds.each { |refund| RefundService.deliver(refund) }

        [
          (MANUAL_REFUND_NOTE if settlement.manual),
          *settlement.refunds.map { |refund| REFUND_NOTES[refund.status] }
        ].compact.uniq.join('; ').presence
      end

      private

      def record!(payment, amount, key:, reason:)
        RefundService.record(payment: payment, amount: amount, key: key, reason: reason)
      rescue RefundService::Error => e
        raise RefundError, "Refund failed: #{e.message}"
      end
    end
  end
end
