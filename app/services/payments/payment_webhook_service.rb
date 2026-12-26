# frozen_string_literal: true

module Payments
  # Payment events pushed by the gateways to POST /api/v1/payments/webhooks/:gateway.
  #
  # Every event must be signed with the gateway's secret (STRIPE_WEBHOOK_SECRET, PAYPAL_WEBHOOK_SECRET);
  # without a secret every event is refused. Stripe's signature is checked by its own library. PayPal is
  # still simulated: X-Webhook-Signature carries "sha256=" and the hex HMAC-SHA256 of the raw body.
  #
  # Each event is applied at most once (payment_webhook_events), and events can arrive in any order: a
  # failure does not undo a completed payment.
  class PaymentWebhookService
    # Which events mean what, and where each one puts the payment's transaction id.
    GATEWAYS = {
      'stripe' => {
        signature_header: 'Stripe-Signature', event_type: 'type',
        events: {
          'payment_intent.succeeded' => [:succeeded, %w[data object id]],
          'payment_intent.payment_failed' => [:failed, %w[data object id]],
          'payment_intent.canceled' => [:cancelled, %w[data object id]],
          'refund.updated' => [:refund_changed, %w[data object payment_intent]],
          'refund.failed' => [:refund_changed, %w[data object payment_intent]],
          'charge.dispute.created' => [:disputed, %w[data object payment_intent]]
        }
      },
      'paypal' => {
        signature_header: 'X-Webhook-Signature', event_type: 'event_type',
        events: {
          'PAYMENT.SALE.COMPLETED' => [:succeeded, %w[resource id]],
          'PAYMENT.SALE.DENIED' => [:failed, %w[resource id]],
          'CUSTOMER.DISPUTE.CREATED' => [:disputed, %w[resource id]]
        }
      }
    }.freeze

    class << self
      # @param headers [ActionDispatch::Http::Headers] The request's headers, one of which is the signature
      # @return [Hash] { status: HTTP status symbol, body: Hash }
      def receive(gateway:, raw_body:, headers:)
        config = GATEWAYS[gateway]
        return reply(:not_found, error: 'Unknown gateway') unless config

        secret = ENV.fetch("#{gateway.upcase}_WEBHOOK_SECRET", nil)
        return reply(:service_unavailable, error: 'Webhook secret not configured') if secret.blank?

        signature = headers[config[:signature_header]].to_s
        unless send(:"valid_#{gateway}_signature?", raw_body, signature, secret)
          return reply(:unauthorized, error: 'Invalid signature')
        end

        apply(gateway, config, JSON.parse(raw_body))
      rescue JSON::ParserError
        reply(:bad_request, error: 'Invalid JSON')
      end

      private

      # Also refuses an event signed more than five minutes ago, so a recorded one cannot be replayed.
      def valid_stripe_signature?(raw_body, signature, secret)
        ::Stripe::Webhook::Signature.verify_header(raw_body, signature, secret)
      rescue ::Stripe::SignatureVerificationError
        false
      end

      def valid_paypal_signature?(raw_body, signature, secret)
        expected = "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', secret, raw_body)}"
        ActiveSupport::SecurityUtils.secure_compare(expected, signature)
      end

      def apply(gateway, config, event)
        event_id = event['id'].to_s
        return reply(:bad_request, error: 'Event id is missing') if event_id.blank?

        event_type = event[config[:event_type]]
        action, transaction_id_path = config[:events][event_type]
        return reply(:ok, ignored: "Unhandled event: #{event_type}") unless action

        payment = find_payment(gateway, event.dig(*transaction_id_path))
        return reply(:not_found, error: 'Payment not found') unless payment

        apply_event(gateway, event, event_type, payment, action)
      end

      def apply_event(gateway, event, event_type, payment, action)
        refund = nil
        # requires_new: a duplicate rolls back to its own savepoint, not an outer transaction.
        PaymentWebhookEvent.transaction(requires_new: true) do
          PaymentWebhookEvent.create!(gateway: gateway, event_id: event['id'], event_type: event_type, payment: payment)
          payment.order.with_lock { refund = send(action, payment.reload, event) }
        end
        RefundService.deliver(refund) if refund
        reply(:ok, processed: true)
      rescue ActiveRecord::RecordNotUnique
        reply(:ok, duplicate: true)
      end

      def find_payment(gateway, transaction_id)
        return if transaction_id.blank?

        Payment.joins(:payment_method).find_by(transaction_id: transaction_id,
                                               payment_methods: { gateway_type: gateway })
      end

      # The actions run under the order's lock. The callbacks on Payment keep the order's payment_status
      # in step. An action returns the refund to deliver once its transaction has committed, or nil.

      # The money arrived, so the payment is completed even if it had been cancelled here. When the order
      # cannot take it any more (cancelled, or paid another way meanwhile), it goes straight back.
      def succeeded(payment, _event)
        return unless %w[pending processing failed cancelled].include?(payment.status)

        needed = payment.order.can_be_paid?
        payment.update!(status: 'completed', failure_reason: nil, processed_at: Time.current)
        return if needed || !payment.can_be_refunded?

        RefundService.record(payment: payment, amount: payment.amount, key: 'order-not-payable',
                             reason: 'The order could no longer be paid')
      end

      def failed(payment, _event)
        return unless %w[pending processing].include?(payment.status)

        payment.update!(status: 'failed', failure_reason: 'Declined by the gateway', processed_at: Time.current)
        nil
      end

      def cancelled(payment, _event)
        payment.mark_as_cancelled!(reason: 'Cancelled at the gateway') if payment.open?
        nil
      end

      # Refunds made in the gateway's own dashboard are not known here and are left alone.
      def refund_changed(payment, event)
        id, status, failure_reason = event.dig('data', 'object').values_at('id', 'status', 'failure_reason')
        refund = payment.refunds.find_by(gateway_refund_id: id)
        answer = Gateways::StripeGateway.refund_answer(id: id, status: status, failure_reason: failure_reason)
        RefundService.settle(refund, answer) if refund
        nil
      end

      # A dispute is not lost yet, so the payment keeps its status; the dispute is recorded on it.
      def disputed(payment, event)
        dispute = { 'event_id' => event['id'], 'opened_at' => Time.current.iso8601 }
        payment.update!(metadata: (payment.metadata || {}).merge('dispute' => dispute))
        nil
      end

      def reply(status, **body)
        { status: status, body: body }
      end
    end
  end
end
