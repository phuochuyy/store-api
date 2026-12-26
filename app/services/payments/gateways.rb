# frozen_string_literal: true

module Payments
  # The online payment gateways, one adapter each. An adapter answers:
  #
  #   create_payment(payment)
  #     => { status:, transaction_id:, gateway_response:, client_secret:, error: }
  #        completed:  the money arrived
  #        processing: the customer still has to pay, with the client_secret; a webhook reports the outcome
  #        cancelled, failed: it can no longer be paid; see error
  #     A payment that already has a transaction_id is looked up, not created again.
  #   cancel_payment(payment)
  #     => { status: } 'cancelled' once the customer can no longer pay it, otherwise what it is instead
  #   refund(refund)
  #     => { status: 'succeeded', 'pending' or 'failed', gateway_refund_id:, error: }
  #     Safe to call again for the same refund.
  #
  # A refusal is an answer. An adapter raises only when it does not know the outcome, e.g. on a timeout.
  # Never call one inside a database transaction: a rollback cannot take the money back.
  # Offline payment methods have no gateway.
  module Gateways
    class NotConfigured < StandardError; end

    def self.for(payment_method)
      type = payment_method.gateway_type
      stripe_key = ENV.fetch('STRIPE_SECRET_KEY', nil)
      return StripeGateway.new(stripe_key) if type == 'stripe' && stripe_key.present?
      # The fake gateway marks orders paid without any money, so real customers must never reach it.
      raise NotConfigured, "The #{type} gateway is not configured" if Rails.env.production?

      FakeGateway.new(type)
    end

    # @return [Boolean] false when the payment may still go through; the webhook then settles it
    def self.cancel(payment)
      self.for(payment.payment_method).cancel_payment(payment)[:status] == 'cancelled'
    rescue StandardError => e
      Rails.logger.error "Payment #{payment.id} could not be cancelled at the gateway: #{e.class}: #{e.message}"
      false
    end
  end
end
