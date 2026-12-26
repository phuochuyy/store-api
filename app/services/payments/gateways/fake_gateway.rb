# frozen_string_literal: true

module Payments
  module Gateways
    # Accepts every payment and refund at once, without moving money.
    class FakeGateway
      def initialize(gateway_type)
        @gateway_type = gateway_type
      end

      def create_payment(_payment)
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
