# frozen_string_literal: true

module Payments
  module Gateways
    # Stripe PaymentIntents. The customer pays in the browser with the client_secret, so card numbers
    # never reach this app, and Stripe reports the outcome through a webhook (PaymentWebhookService).
    class StripeGateway
      # Stripe understood the request and did nothing. Any other error leaves the outcome unknown.
      REFUSALS = [::Stripe::InvalidRequestError, ::Stripe::CardError].freeze

      PAYMENT_STATUSES = { 'succeeded' => 'completed', 'canceled' => 'cancelled' }.freeze
      REFUND_STATUSES = { 'succeeded' => 'succeeded', 'failed' => 'failed', 'canceled' => 'failed' }.freeze

      # Stripe forgets idempotency keys after 24 hours or more. Past this age, a refund is looked for first.
      KEY_LIFETIME = 23.hours

      # The answer for a refund as Stripe describes it, in a response or in a webhook.
      def self.refund_answer(id:, status:, failure_reason: nil)
        { status: REFUND_STATUSES.fetch(status, 'pending'), gateway_refund_id: id, error: failure_reason }
      end

      def initialize(api_key)
        @client = ::Stripe::StripeClient.new(api_key).v1
      end

      def create_payment(payment)
        intent = payment.transaction_id ? find_intent(payment) : create_intent(payment)
        status = PAYMENT_STATUSES.fetch(intent.status, 'processing')
        {
          status: status,
          transaction_id: intent.id,
          gateway_response: { id: intent.id, status: intent.status }.to_json, # never the client_secret
          client_secret: (intent.client_secret if status == 'processing'),
          error: ('The payment was cancelled; start a new one' if status == 'cancelled')
        }
      rescue *REFUSALS => e
        { status: 'failed', error: e.message }
      end

      def cancel_payment(payment)
        return { status: 'cancelled' } if payment.transaction_id.blank? # nobody was given its client_secret

        @client.payment_intents.cancel(payment.transaction_id)
        { status: 'cancelled' }
      rescue ::Stripe::InvalidRequestError
        { status: PAYMENT_STATUSES.fetch(find_intent(payment).status, 'processing') }
      end

      def refund(refund)
        found = find_refund(refund)
        return answer(found) if found

        begin
          answer(create_refund(refund))
        rescue *REFUSALS => e
          { status: 'failed', error: e.message }
        end
      end

      private

      def create_intent(payment)
        @client.payment_intents.create(
          {
            amount: cents(payment.amount),
            currency: payment.currency.downcase,
            automatic_payment_methods: { enabled: true },
            metadata: { payment_id: payment.id, order_id: payment.order_id }
          },
          { idempotency_key: "payment-#{payment.id}-#{payment.created_at.to_i}" }
        )
      end

      def find_intent(payment)
        @client.payment_intents.retrieve(payment.transaction_id)
      end

      def create_refund(refund)
        @client.refunds.create(
          {
            payment_intent: refund.payment.transaction_id,
            amount: cents(refund.amount),
            metadata: { refund_id: refund.id }
          },
          { idempotency_key: "refund-#{refund.id}-#{refund.created_at.to_i}" }
        )
      end

      def find_refund(refund)
        return @client.refunds.retrieve(refund.gateway_refund_id) if refund.gateway_refund_id
        return if refund.created_at > KEY_LIFETIME.ago

        all = @client.refunds.list({ payment_intent: refund.payment.transaction_id, limit: 100 })
        all.auto_paging_each.find { |sent| sent.metadata.to_h[:refund_id] == refund.id.to_s }
      end

      def answer(sent)
        self.class.refund_answer(id: sent.id, status: sent.status, failure_reason: sent.to_h[:failure_reason])
      end

      # Prices are in USD, so every amount has cents.
      def cents(amount)
        (amount * 100).to_i
      end
    end
  end
end
