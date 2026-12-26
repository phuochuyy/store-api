# frozen_string_literal: true

module Payments
  class PaymentMethodCreationService
    class << self
      # @param params [Hash] Payment method parameters
      # @return [Hash] Result with success status and payment method
      def create_payment_method(params)
        payment_method = PaymentMethod.new(params)

        if payment_method.save
          {
            success: true,
            payment_method: payment_method,
            message: 'Payment method created successfully'
          }
        else
          {
            success: false,
            errors: payment_method.errors.full_messages,
            message: 'Failed to create payment method'
          }
        end
      rescue StandardError => e
        ErrorReport.answer(e, 'Payment method creation failed')
      end

      # @param payment_method [PaymentMethod] The payment method to update
      # @param params [Hash] Update parameters
      # @return [Hash] Result with success status
      def update_payment_method(payment_method, params)
        return { success: false, error: 'Payment method not found' } unless payment_method

        if payment_method.update(params)
          {
            success: true,
            payment_method: payment_method,
            message: 'Payment method updated successfully'
          }
        else
          {
            success: false,
            errors: payment_method.errors.full_messages,
            message: 'Failed to update payment method'
          }
        end
      rescue StandardError => e
        ErrorReport.answer(e, 'Payment method update failed')
      end
    end
  end
end
