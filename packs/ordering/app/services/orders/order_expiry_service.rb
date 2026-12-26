# frozen_string_literal: true

module Orders
  # Cancels an order nobody paid in time, so that its stock and discount can be used again. See
  # Order.unpaid_since for the orders this concerns.
  class OrderExpiryService
    TIME_TO_PAY = 30.minutes

    class << self
      def expired
        Order.unpaid_since(TIME_TO_PAY.ago)
      end

      # The gateway is asked first: the customer may have paid without the webhook arriving.
      # @return [Boolean] Whether the order was cancelled
      def expire(order)
        open_payments(order).select(&:transaction_id).each do |payment|
          return false if Payments::PaymentProcessingCoreService.refresh(payment)[:unanswered]
        end
        # A payment that can no longer be withdrawn has arrived or is on its way, e.g. from a bank.
        withdrawn = open_payments(order).all? do |payment|
          Payments::PaymentProcessingCoreService.withdraw(payment, reason: 'Not paid in time')
        end

        withdrawn && OrderCancellationService.expire_order(order)[:success]
      end

      private

      def open_payments(order)
        order.payments.open_online.to_a
      end
    end
  end
end
