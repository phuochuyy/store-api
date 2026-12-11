# frozen_string_literal: true

module Payments
  # Checks that a payment method can take payments. The online gateways are still simulated
  # (real Stripe and PayPal come in roadmap phase E3), so for them it only checks that a gateway
  # configuration is present.
  class PaymentMethodValidationService
    class << self
      # @param payment_method [PaymentMethod]
      # @return [Hash] { success:, errors:, message: }
      def validate_payment_method_config(payment_method)
        errors = config_errors(payment_method)
        if errors.empty?
          { success: true, errors: [], message: 'Payment method configuration is valid' }
        else
          { success: false, errors: errors, message: 'Payment method configuration has errors' }
        end
      end

      private

      def config_errors(payment_method)
        errors = []
        errors << 'Name is required' if payment_method.name.blank?
        errors.concat(gateway_errors(payment_method), fee_errors(payment_method))
      end

      def gateway_errors(payment_method)
        unless PaymentMethod.gateway_types.key?(payment_method.gateway_type)
          return ["Unsupported gateway type: #{payment_method.gateway_type.inspect}"]
        end
        return [] if payment_method.offline? || payment_method.gateway_configured?

        ['Gateway configuration is missing']
      end

      def fee_errors(payment_method)
        errors = []
        unless payment_method.processing_fee_percentage.to_d.between?(0, 100)
          errors << 'Fee percentage must be between 0 and 100'
        end
        errors << 'Fixed fee cannot be negative' if payment_method.processing_fee_fixed.to_d.negative?
        errors
      end
    end
  end
end
