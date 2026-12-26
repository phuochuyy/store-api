# frozen_string_literal: true

module Payments
  # Starts the payment of an order. An order has one online payment under way at most: asking again
  # answers the same one, and choosing another method first cancels it at its gateway. So the customer
  # cannot pay twice from two browser tabs.
  class PaymentProcessingCoreService
    class Error < StandardError; end

    class << self
      # @param order [Order] The order to pay
      # @param payment_method [PaymentMethod] The payment method to use
      # @return [Hash] { success: true, payment:, message: } or { success: false, error:, payment: }. While
      #   the customer still has to pay, a client_secret: or an approval_url: says how.
      def process_payment(order:, payment_method:)
        return { success: false, error: 'Order not found' } unless order
        return { success: false, error: 'Payment method not found' } unless payment_method

        check_payable!(order, payment_method)
        gateway = Gateways.for(payment_method) unless payment_method.offline?
        withdraw_other_payments(order, payment_method)
        payment = order.with_lock { find_or_create_payment(order, payment_method) }
        return { success: true, payment: payment, message: 'Payment awaiting confirmation' } unless gateway

        start(order, payment, gateway)
      rescue Error => e
        { success: false, error: e.message }
      rescue StandardError => e
        Rails.logger.error "Payment processing error: #{e.class}: #{e.message}"
        Rails.logger.error e.backtrace.join("\n")

        { success: false, error: 'Payment processing failed' }
      end

      # Asks the gateway how a payment stands, which also takes the money of one the customer has approved.
      # @return [Hash] The gateway's answer (see Gateways), with unanswered: true when there was none
      def refresh(payment)
        ask_and_settle(payment, Gateways.for(payment.payment_method))
      end

      # Cancels an open payment at its gateway, then here.
      # @return [Payment, nil] nil when it is too late, or the gateway did not answer
      def withdraw(payment, reason:)
        return unless Gateways.cancel(payment)

        payment.order.with_lock do
          payment.reload
          payment.mark_as_cancelled!(reason: reason) if payment.open?
        end
        payment
      end

      private

      def check_payable!(order, payment_method)
        raise Error, 'Order cannot be paid' unless order.can_be_paid?
        raise Error, 'Payment method is not active' unless payment_method.is_active?
      end

      # The gateway is asked first: if it is too late to cancel, the customer has just paid.
      def withdraw_other_payments(order, payment_method)
        order.payments.open_online.reject { |payment| reusable?(payment, order, payment_method) }.each do |payment|
          next if withdraw(payment, reason: 'Replaced by another payment')

          raise Error, 'A payment for this order is already being processed'
        end
      end

      def reusable?(payment, order, payment_method)
        payment.payment_method_id == payment_method.id && payment.amount == order.total_amount
      end

      # Runs under the order's lock.
      def find_or_create_payment(order, payment_method)
        check_payable!(order, payment_method)
        under_way = order.payments.open_online.recent.first
        if under_way
          return under_way if reusable?(under_way, order, payment_method)

          raise Error, 'Another payment for this order has just been started'
        end

        Payment.create!(order: order, payment_method: payment_method, amount: order.total_amount,
                        status: 'pending', metadata: {})
      end

      def start(order, payment, gateway)
        answer = ask_and_settle(payment, gateway)
        payment.reload
        order.reload
        return { success: false, error: answer[:error], payment: payment } if answer[:error]
        return { success: true, payment: payment, message: 'Payment processed successfully' } if payment.completed?
        # The order was cancelled meanwhile. Nobody is told how to pay, and money that did arrive went back.
        return { success: false, error: 'Order cannot be paid', payment: payment } unless payment.processing?

        { success: true, payment: payment, message: 'Payment started', **answer.slice(:client_secret, :approval_url) }
      end

      def ask_and_settle(payment, gateway)
        answer = ask_gateway(gateway, payment)
        # Its details could not be read this time, but the customer can still pay it.
        return answer if answer[:status] == 'failed' && payment.transaction_id

        refund = payment.order.with_lock { PaymentSettlementService.settle(payment.reload, answer) }
        RefundService.deliver(refund) if refund
        answer
      end

      # Without an answer the payment fails, and trying again starts a new one. If the gateway did create
      # it, nobody was told how to pay it.
      def ask_gateway(gateway, payment)
        gateway.create_payment(payment)
      rescue StandardError => e
        Rails.logger.error "Payment #{payment.id} got no answer from the gateway: #{e.class}: #{e.message}"
        { status: 'failed', error: 'The payment gateway did not answer; try again', unanswered: true }
      end
    end
  end
end
