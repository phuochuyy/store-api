# frozen_string_literal: true

module Payments
  # Refunds an online payment, in full or in part, as often as its amount allows.
  #
  # A refund is recorded first, which holds its amount, and then delivered to the gateway. Each refund
  # has a key: asking again with the same key answers the same refund, so a retry or a double click
  # does not pay twice. If the gateway gives no clear answer the refund stays pending, and
  # RetryPendingRefundsJob delivers it again.
  class RefundService
    class Error < StandardError; end

    class << self
      # Record and deliver. Arguments and errors as for #record.
      # @return [Hash] { success: true, refund:, message: } or { success: false, error: }
      def refund(**attributes)
        deliver(record(**attributes))
      rescue Error => e
        { success: false, error: e.message }
      end

      # Under the order's lock, so that refunds sent together cannot give back more than was paid.
      # Callers that run a transaction record inside it and deliver once it has committed.
      # @param key [String] Identifies this refund among those of the payment
      # @param requested_by [User, nil] The admin who asked for it
      # @return [Refund]
      # @raise [Error] When the payment cannot be refunded by this amount
      def record(payment:, amount:, key:, reason: nil, requested_by: nil)
        payment.order.with_lock do
          payment.reload
          existing = payment.refunds.find_by(idempotency_key: key)
          next check_same_amount!(existing, amount) if existing

          raise Error, 'Payment cannot be refunded' unless payment.can_be_refunded?

          left = payment.refundable_amount
          raise Error, "Refund amount exceeds the #{left} left to refund" if amount > left

          payment.refunds.create!(amount: amount, idempotency_key: key, reason: reason, requested_by: requested_by)
        end
      end

      # @return [Hash] as #refund. The refund is still pending when the gateway needs more time.
      def deliver(refund)
        settle(refund, ask_gateway(refund)) if refund.pending?
        return { success: false, error: refund.failure_reason } if refund.failed?

        message = refund.pending? ? 'Refund accepted; the gateway is processing it' : 'Refund processed successfully'
        { success: true, refund: refund, message: message }
      rescue Error => e
        { success: false, error: e.message }
      end

      # Applies the gateway's answer (see Gateways). A refund that went through can still fail later, when
      # the customer's bank sends the money back; a failed one is final, as its amount can be refunded again.
      def settle(refund, answer)
        refund.payment.order.with_lock do
          refund.reload
          refund.update!(gateway_refund_id: answer[:gateway_refund_id]) unless refund.gateway_refund_id
          next if refund.failed? || ['pending', refund.status].include?(answer[:status])

          failure_reason = answer[:error] || 'Refused by the gateway' if answer[:status] == 'failed'
          refund.update!(status: answer[:status], failure_reason: failure_reason, processed_at: Time.current)
          record_outcome(refund)
        end
      end

      private

      def record_outcome(refund)
        refund.payment.reload.update_refund_status!
        Invoices::CreditNoteService.follow(refund)
        refund.succeeded? ? Orders::Notifier.refunded(refund) : Orders::Notifier.refund_failed(refund)
      end

      def check_same_amount!(refund, amount)
        return refund if refund.amount == amount

        raise Error, 'This key was already used for a refund of another amount'
      end

      def ask_gateway(refund)
        Gateways.for(refund.payment.payment_method).refund(refund)
      rescue StandardError => e
        Rails.logger.error "Refund #{refund.id} got no answer from the gateway: #{e.class}: #{e.message}"
        raise Error, 'The gateway did not answer; the refund will be sent again'
      end
    end
  end
end
