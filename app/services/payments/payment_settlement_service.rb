# frozen_string_literal: true

module Payments
  # Applies what a gateway says about a payment, in a response or in a webhook. The two can arrive in any
  # order, and more than once.
  class PaymentSettlementService
    class << self
      # Runs under the order's lock, with the payment just reloaded.
      # @param answer [Hash] See Gateways
      # @return [Refund, nil] A refund to deliver once the transaction has committed
      def settle(payment, answer)
        return complete(payment, answer) if answer[:status] == 'completed'
        return unless payment.open?

        payment.update!(gateway_details(payment, answer).merge(
                          status: answer[:status], failure_reason: answer[:error],
                          processed_at: (Time.current unless answer[:status] == 'processing')
                        ))
        nil
      end

      private

      # The money arrived, so the payment is completed even if it had been cancelled here. When the order
      # cannot take it any more (cancelled, or paid another way meanwhile), it goes straight back.
      def complete(payment, answer)
        return unless %w[pending processing failed cancelled].include?(payment.status)

        needed = payment.order.can_be_paid?
        payment.update!(gateway_details(payment, answer).merge(
                          status: 'completed', failure_reason: nil, processed_at: Time.current
                        ))
        return if needed || !payment.can_be_refunded?

        RefundService.record(payment: payment, amount: payment.amount, key: 'order-not-payable',
                             reason: 'The order could no longer be paid')
      end

      # A webhook says less than a response, and must not erase what is known.
      def gateway_details(payment, answer)
        %i[transaction_id capture_id gateway_response].index_with { |name| answer[name] || payment[name] }
      end
    end
  end
end
