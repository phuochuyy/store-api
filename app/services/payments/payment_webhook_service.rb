# frozen_string_literal: true

module Payments
  # Payment events pushed by the gateways to POST /api/v1/payments/webhooks/:gateway.
  #
  # Every event must be signed by the gateway, and is refused while the app does not have what it needs to
  # check that (STRIPE_WEBHOOK_SECRET, PAYPAL_WEBHOOK_ID).
  #
  # Each event is applied at most once (payment_webhook_events), and events can arrive in any order: a
  # failure does not undo a completed payment.
  class PaymentWebhookService
    ORDER_OF_CAPTURE = %w[supplementary_data related_ids order_id].freeze

    # The events that matter: what each one means, which id it carries and where in the object it is about.
    GATEWAYS = {
      'stripe' => {
        adapter: Gateways::StripeGateway, secret: 'STRIPE_WEBHOOK_SECRET',
        event_type: 'type', object: %w[data object],
        events: {
          'payment_intent.succeeded' => [:succeeded, :transaction_id, %w[id]],
          'payment_intent.payment_failed' => [:failed, :transaction_id, %w[id]],
          'payment_intent.canceled' => [:cancelled, :transaction_id, %w[id]],
          'refund.updated' => [:refund_changed, :gateway_refund_id, %w[id]],
          'refund.failed' => [:refund_changed, :gateway_refund_id, %w[id]],
          'charge.dispute.created' => [:disputed, :transaction_id, %w[payment_intent]]
        }
      },
      'paypal' => {
        adapter: Gateways::PaypalGateway, secret: 'PAYPAL_WEBHOOK_ID',
        event_type: 'event_type', object: %w[resource],
        events: {
          'CHECKOUT.ORDER.APPROVED' => [:approved, :transaction_id, %w[id]],
          'PAYMENT.CAPTURE.COMPLETED' => [:captured, :transaction_id, ORDER_OF_CAPTURE],
          'PAYMENT.CAPTURE.DECLINED' => [:failed, :transaction_id, ORDER_OF_CAPTURE],
          'PAYMENT.CAPTURE.DENIED' => [:failed, :transaction_id, ORDER_OF_CAPTURE],
          'PAYMENT.REFUND.FAILED' => [:refund_changed, :gateway_refund_id, %w[id]],
          'CUSTOMER.DISPUTE.CREATED' => [:disputed, :capture_id, ['disputed_transactions', 0, 'seller_transaction_id']]
        }
      }
    }.freeze

    class << self
      # @param headers [ActionDispatch::Http::Headers] The request's headers, which carry the signature
      # @return [Hash] { status: HTTP status symbol, body: Hash }
      def receive(gateway:, raw_body:, headers:)
        config = GATEWAYS[gateway]
        return reply(:not_found, error: 'Unknown gateway') unless config

        secret = ENV.fetch(config[:secret], nil)
        return reply(:service_unavailable, error: 'Webhook secret not configured') if secret.blank?
        unless send(:"valid_#{gateway}_signature?", raw_body, headers, secret)
          return reply(:unauthorized, error: 'Invalid signature')
        end

        apply(gateway, config, JSON.parse(raw_body))
      rescue JSON::ParserError
        reply(:bad_request, error: 'Invalid JSON')
      rescue Gateways::PaypalWebhookSignature::CertificateUnavailable => e
        Rails.logger.error "PayPal's certificate could not be read: #{e.message}"
        reply(:service_unavailable, error: 'The signature could not be checked')
      end

      private

      # Also refuses an event signed more than five minutes ago, so a recorded one cannot be replayed.
      def valid_stripe_signature?(raw_body, headers, secret)
        ::Stripe::Webhook::Signature.verify_header(raw_body, headers['Stripe-Signature'].to_s, secret)
      rescue ::Stripe::SignatureVerificationError
        false
      end

      def valid_paypal_signature?(raw_body, headers, webhook_id)
        Gateways::PaypalWebhookSignature.new(raw_body, headers, webhook_id).valid?
      end

      def apply(gateway, config, event)
        return reply(:bad_request, error: 'Event id is missing') if event['id'].blank?

        event_type = event[config[:event_type]]
        action, id_name, id_path = config[:events][event_type]
        return reply(:ok, ignored: "Unhandled event: #{event_type}") unless action

        object = event.dig(*config[:object]) || {}
        payment = find_payment(gateway, id_name, object.dig(*id_path))
        return reply_unknown(action) unless payment
        return capture_approved(payment) if action == :approved

        apply_event(gateway, event_type, event['id'], payment) { send(action, payment, object, event, config) }
      end

      # The block runs under the order's lock and answers a refund to deliver after the commit, or nil.
      # The callbacks on Payment keep the order's payment_status in step.
      def apply_event(gateway, event_type, event_id, payment)
        refund = nil
        # requires_new: a duplicate rolls back to its own savepoint, not an outer transaction.
        PaymentWebhookEvent.transaction(requires_new: true) do
          PaymentWebhookEvent.create!(gateway: gateway, event_id: event_id, event_type: event_type, payment: payment)
          payment.order.with_lock do
            payment.reload
            refund = yield
          end
        end
        RefundService.deliver(refund) if refund
        reply(:ok, processed: true)
      rescue ActiveRecord::RecordNotUnique
        reply(:ok, duplicate: true)
      end

      def find_payment(gateway, id_name, id)
        return if id.blank?

        payments = Payment.joins(:payment_method).where(payment_methods: { gateway_type: gateway })
        return payments.find_by(id_name => id) unless id_name == :gateway_refund_id

        payments.find_by(id: Refund.where(id_name => id).select(:payment_id))
      end

      # A refund made in the gateway's own dashboard is not known here and is left alone. Another unknown
      # payment is an error, so that the gateway sends the event again.
      def reply_unknown(action)
        return reply(:ok, ignored: 'Unknown refund') if action == :refund_changed

        reply(:not_found, error: 'Payment not found')
      end

      # The customer agreed to pay, and the app takes the money. Not recorded as an event, because it calls
      # the gateway and doing it twice is harmless. Without an answer, PayPal sends the event again.
      def capture_approved(payment)
        return reply(:ok, ignored: 'The payment is closed') unless payment.open?

        answer = PaymentProcessingCoreService.refresh(payment)
        return reply(:service_unavailable, error: 'The gateway did not answer') if answer[:unanswered]

        reply(:ok, processed: true)
      end

      def succeeded(payment, _object, _event, _config)
        PaymentSettlementService.settle(payment, { status: 'completed' })
      end

      def captured(payment, capture, _event, _config)
        PaymentSettlementService.settle(payment, { status: 'completed', capture_id: capture['id'] })
      end

      def failed(payment, _object, _event, _config)
        return unless payment.pending? || payment.processing?

        PaymentSettlementService.settle(payment, { status: 'failed', error: 'Declined by the gateway' })
      end

      def cancelled(payment, _object, _event, _config)
        PaymentSettlementService.settle(payment, { status: 'cancelled', error: 'Cancelled at the gateway' })
      end

      def refund_changed(payment, sent, _event, config)
        answer = config[:adapter].refund_answer(id: sent['id'], status: sent['status'],
                                                failure_reason: sent['failure_reason'])
        RefundService.settle(payment.refunds.find_by!(gateway_refund_id: sent['id']), answer)
        nil
      end

      # A dispute is not lost yet, so the payment keeps its status; the dispute is recorded on it.
      def disputed(payment, _object, event, _config)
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
