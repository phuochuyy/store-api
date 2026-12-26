# frozen_string_literal: true

module Payments
  module Gateways
    # Accepts every payment and refund at once, without moving money.
    class FakeGateway
      def initialize(gateway_type)
        @gateway_type = gateway_type
      end

      # It completes its own payments at once. So one that is still open belongs to a real gateway, whose
      # credentials are gone, and must not count as paid.
      def create_payment(payment)
        if payment.transaction_id
          return { status: 'cancelled', error: 'The payment can no longer be completed; start a new one' }
        end

        {
          status: 'completed',
          transaction_id: "#{@gateway_type}_#{SecureRandom.hex(8)}",
          gateway_response: { status: 'succeeded' }.to_json
        }
      end

      def cancel_payment(_payment)
        { status: 'cancelled' }
      end

      def refund(_refund)
        { status: 'succeeded', gateway_refund_id: "#{@gateway_type}_refund_#{SecureRandom.hex(8)}" }
      end
    end
  end
end
