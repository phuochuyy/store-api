# frozen_string_literal: true

module Payments
  class PaymentProcessingCoreService
    class << self
      # Process a payment for an order
      # @param order [Order] The order to process payment for
      # @param payment_method [PaymentMethod] The payment method to use
      # @param payment_data [Hash] Additional payment data (card details, etc.)
      # @return [Hash] Result with success status and payment information
      def process_payment(order:, payment_method:, payment_data: {})
        return { success: false, error: 'Order not found' } unless order
        return { success: false, error: 'Payment method not found' } unless payment_method

        order.with_lock do
          next { success: false, error: 'Order cannot be paid' } unless order.can_be_paid?
          next { success: false, error: 'Payment method is not active' } unless payment_method.is_active?

          payment = create_payment_record(order, payment_method, order.total_amount, payment_data)
          next { success: true, payment: payment, message: 'Payment awaiting confirmation' } if payment_method.offline?

          result = Gateways.for(payment_method).create_payment(payment, payment_data)
          update_payment_status(payment, result)
          result.merge(payment: payment)
        end
      rescue StandardError => e
        Rails.logger.error "Payment processing error: #{e.message}"
        Rails.logger.error e.backtrace.join("\n")

        { success: false, error: 'Payment processing failed', details: e.message }
      end

      private

      def create_payment_record(order, payment_method, order_total_amount, payment_data)
        Payment.create!(
          order: order,
          payment_method: payment_method,
          amount: order_total_amount,
          status: 'pending',
          transaction_id: nil,
          gateway_response: nil,
          metadata: payment_data
        )
      end

      def update_payment_status(payment, result)
        if result[:success]
          payment.update!(
            status: 'completed',
            transaction_id: result[:transaction_id],
            gateway_response: result[:gateway_response],
            processed_at: Time.current
          )
        else
          payment.update!(
            status: 'failed',
            gateway_response: result[:gateway_response],
            failure_reason: result[:error]
          )
        end
      end
    end
  end
end
