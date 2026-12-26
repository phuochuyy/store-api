# frozen_string_literal: true

module Payments
  module Gateways
    # PayPal orders. The customer approves the order on PayPal's site (approval_url), and then this app has to
    # capture it: until then no money moves. So an order that must not be paid is just never captured, and
    # there is nothing to cancel at PayPal.
    #
    # The payment's transaction_id is the PayPal order, and its capture_id the capture.
    class PaypalGateway
      # The money arrived, whatever happened to it later.
      PAID = %w[COMPLETED PARTIALLY_REFUNDED REFUNDED].freeze
      REFUND_STATUSES = { 'COMPLETED' => 'succeeded', 'FAILED' => 'failed', 'CANCELLED' => 'failed' }.freeze

      # PayPal remembers the request id of a refund for 45 days. Later, sending it again could pay twice.
      REFUND_ID_LIFETIME = 40.days

      # The answer for a refund as PayPal describes it, in a response or in a webhook.
      def self.refund_answer(id:, status:, failure_reason: nil)
        { status: REFUND_STATUSES.fetch(status, 'pending'), gateway_refund_id: id, error: failure_reason }
      end

      def initialize(client_id, client_secret)
        @client = PaypalClient.new(client_id, client_secret)
      end

      # Captures the order once the customer has approved it.
      def create_payment(payment)
        return start(payment) unless payment.transaction_id

        order = find(payment)
        order = capture(payment) if order['status'] == 'APPROVED'
        answer(order)
      rescue PaypalClient::Refused => e
        Rails.logger.warn "PayPal refused payment #{payment.id}: #{e.issue}: #{e.message}"
        { status: 'cancelled', error: 'PayPal declined the payment or it expired; start a new one' }
      end

      def cancel_payment(payment)
        return { status: 'cancelled' } if payment.transaction_id.blank?

        order = find(payment)
        captured?(order) ? answer(order).slice(:status) : { status: 'cancelled' }
      rescue PaypalClient::Refused
        { status: 'cancelled' } # PayPal has dropped the order
      end

      def refund(refund)
        known = refund.gateway_refund_id
        sent = known ? @client.get("/v2/payments/refunds/#{known}") : send_refund(refund)
        self.class.refund_answer(id: sent['id'], status: sent['status'],
                                 failure_reason: sent.dig('status_details', 'reason'))
      end

      private

      def start(payment)
        answer(create_order(payment))
      rescue PaypalClient::Refused => e
        { status: 'failed', error: e.message }
      end

      def create_order(payment)
        return_url = ENV.fetch('PAYPAL_RETURN_URL', nil).presence
        body = {
          intent: 'CAPTURE',
          purchase_units: [{ amount: money(payment, payment.amount), custom_id: payment.id.to_s }],
          payment_source: {
            paypal: {
              experience_context: {
                user_action: 'PAY_NOW', shipping_preference: 'NO_SHIPPING', # the shop has the address already
                return_url: return_url, cancel_url: return_url
              }.compact
            }
          }
        }
        @client.post('/v2/checkout/orders', body, request_id: "payment-#{payment.id}-#{payment.created_at.to_i}")
      end

      # Orders are only kept for a while, so a payment that was captured is found by its capture.
      def find(payment)
        return @client.get("/v2/checkout/orders/#{payment.transaction_id}") unless payment.capture_id

        order_with(payment, @client.get("/v2/payments/captures/#{payment.capture_id}"))
      end

      def order_with(payment, capture)
        { 'id' => payment.transaction_id, 'status' => 'COMPLETED',
          'purchase_units' => [{ 'payments' => { 'captures' => [capture] } }] }
      end

      def capture(payment)
        path = "/v2/checkout/orders/#{payment.transaction_id}"
        @client.post("#{path}/capture", {}, request_id: "capture-#{payment.transaction_id}")
      rescue PaypalClient::Refused => e
        raise unless e.issue == 'ORDER_ALREADY_CAPTURED'

        @client.get(path)
      end

      def captured?(order)
        captures(order).any?
      end

      def captures(order)
        order.dig('purchase_units', 0, 'payments', 'captures') || []
      end

      def answer(order)
        capture = captures(order).last || {}
        status = payment_status(order, capture)
        {
          status: status,
          transaction_id: order['id'],
          capture_id: capture['id'],
          gateway_response: { id: order['id'], status: order['status'], capture: capture['status'] }.compact.to_json,
          approval_url: (approval_url(order) if status == 'processing' && capture.empty?),
          error: ('PayPal declined the payment; start a new one' if status == 'cancelled')
        }
      end

      def payment_status(order, capture)
        return order['status'] == 'VOIDED' ? 'cancelled' : 'processing' if capture.empty?
        return 'completed' if PAID.include?(capture['status'])

        capture['status'] == 'PENDING' ? 'processing' : 'cancelled'
      end

      def approval_url(order)
        Array(order['links']).find { |link| %w[payer-action approve].include?(link['rel']) }&.fetch('href')
      end

      # PayPal has no way to look for a refund, only this request id.
      def send_refund(refund)
        if refund.created_at < REFUND_ID_LIFETIME.ago
          raise PaypalClient::Failure, 'Too old to send again; check it at PayPal'
        end

        payment = refund.payment
        return refused_refund('This payment was not taken by PayPal') unless payment.capture_id

        @client.post("/v2/payments/captures/#{payment.capture_id}/refund",
                     { amount: money(payment, refund.amount), custom_id: refund.id.to_s },
                     request_id: "refund-#{refund.id}-#{refund.created_at.to_i}")
      rescue PaypalClient::Refused => e
        refused_refund(e.message)
      end

      def refused_refund(reason)
        { 'status' => 'FAILED', 'status_details' => { 'reason' => reason } }
      end

      def money(payment, amount)
        { currency_code: payment.currency, value: format('%.2f', amount) }
      end
    end
  end
end
