# frozen_string_literal: true

module Payments
  # The online payment gateways, one adapter each. An adapter answers:
  #
  #   create_payment(payment, payment_data)
  #     => { success: true, transaction_id:, gateway_response: } or { success: false, error:, gateway_response: }
  #   refund(refund)
  #     => { success: true, gateway_refund_id: } or { success: false, error: }
  #
  # A refusal is an answer. An adapter raises only when it does not know the outcome, e.g. on a timeout.
  # Offline payment methods have no gateway.
  module Gateways
    ADAPTERS = { 'stripe' => FakeGateway, 'paypal' => FakeGateway, 'wallet' => FakeGateway }.freeze

    def self.for(payment_method)
      ADAPTERS.fetch(payment_method.gateway_type).new(payment_method.gateway_type)
    end
  end
end
