# frozen_string_literal: true

module Invoices
  class CreditNoteService
    class << self
      # Follows the outcome of a refund, in the same transaction and under the order's lock. The refund of a
      # payment the order did not need, such as one that came too late, has no invoice to correct.
      def follow(refund)
        invoice = refund.payment.invoice
        return unless invoice

        if refund.succeeded?
          CreditNote.create!(invoice: invoice, refund: refund, amount: refund.amount,
                             tax_amount: tax_in(refund.amount, invoice))
        else
          refund.credit_note&.update!(voided_at: Time.current)
        end
      end

      private

      # The tax in proportion to the amount. Counted from the start, so that the credit notes of a fully
      # refunded invoice add up to its tax whatever the rounding.
      def tax_in(amount, invoice)
        earlier = invoice.credit_notes.valid_ones
        credited = earlier.sum(:amount) + amount
        (invoice.tax_amount * credited / invoice.total_amount).round(2) - earlier.sum(:tax_amount)
      end
    end
  end
end
