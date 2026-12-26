# frozen_string_literal: true

module Payments
  # The online payment gateways, one adapter each. An adapter answers:
  #
  #   create_payment(payment)
  #     => { status:, transaction_id:, capture_id:, gateway_response:, client_secret:, approval_url:, error: }
  #        completed:  the money arrived
  #        processing: the customer still has to pay, in the browser with the client_secret or on the
  #                    gateway's site at the approval_url; a webhook reports the outcome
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

    # What each real gateway needs to be used; its adapter is created with these.
    CREDENTIALS = {
      'stripe' => %w[STRIPE_SECRET_KEY],
      'paypal' => %w[PAYPAL_CLIENT_ID PAYPAL_CLIENT_SECRET]
    }.freeze

    def self.for(payment_method)
      type = payment_method.gateway_type
      credentials = CREDENTIALS.fetch(type, []).map { |name| ENV.fetch(name, nil) }
      if credentials.any? && credentials.all?(&:present?)
        return const_get("#{type.capitalize}Gateway").new(*credentials)
      end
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
