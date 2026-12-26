# frozen_string_literal: true

module Payments
  # Refunds an online payment, in full or in part, as often as its amount allows.
  #
  # The refund is recorded first, which holds its amount, and then sent to the gateway. Each refund
  # has a key: asking again with the same key answers the same refund, so a retry or a double click
  # does not pay twice. If the gateway gives no clear answer the refund stays pending, and asking again
  # sends it once more.
  class RefundService
    class Error < StandardError; end

    class << self
      # @param key [String] Identifies this refund among those of the payment
      # @param requested_by [User, nil] The admin who asked for it
      # @return [Hash] { success: true, refund:, message: } or { success: false, error: }
      def refund(payment:, amount:, key:, reason: nil, requested_by: nil)
        refund = find_or_record(payment, amount, key, reason: reason, requested_by: requested_by)
        send_to_gateway(refund) if refund.pending?
        raise Error, refund.failure_reason if refund.failed?

        { success: true, refund: refund, message: 'Refund processed successfully' }
      rescue Error => e
        { success: false, error: e.message }
      end

      private

      # Under the order's lock, so that refunds sent together cannot give back more than was paid.
      def find_or_record(payment, amount, key, **attributes)
        payment.order.with_lock do
          payment.reload
          existing = payment.refunds.find_by(idempotency_key: key)
          next check_same_amount!(existing, amount) if existing

          raise Error, 'Payment cannot be refunded' unless payment.can_be_refunded?

          left = payment.refundable_amount
          raise Error, "Refund amount exceeds the #{left} left to refund" if amount > left

          payment.refunds.create!(amount: amount, idempotency_key: key, **attributes)
        end
      end

      def check_same_amount!(refund, amount)
        return refund if refund.amount == amount

        raise Error, 'This key was already used for a refund of another amount'
      end

      def send_to_gateway(refund)
        result = ask_gateway(refund)
        refund.payment.order.with_lock do
          refund.reload
          next unless refund.pending? # the same request, sent twice, has finished meanwhile

          next refund.update!(status: 'failed', failure_reason: result[:error]) unless result[:success]

          complete!(refund, result)
        end
      end

      def ask_gateway(refund)
        Gateways.for(refund.payment.payment_method).refund(refund)
      rescue StandardError => e
        Rails.logger.error "Refund #{refund.id} got no answer from the gateway: #{e.class}: #{e.message}"
        raise Error, 'The gateway did not answer; try again with the same key'
      end

      def complete!(refund, result)
        refund.update!(status: 'succeeded', gateway_refund_id: result[:gateway_refund_id],
                       processed_at: Time.current)
        refund.payment.reload.update_refund_status!
      end
    end
  end
end
