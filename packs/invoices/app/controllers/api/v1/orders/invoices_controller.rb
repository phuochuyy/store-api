# frozen_string_literal: true

module Api
  module V1
    module Orders
      # The invoice of an order and its credit notes, for the order's customer and admins.
      class InvoicesController < Api::V1::BaseController
        before_action :set_invoice

        # GET /api/v1/orders/:order_id/invoice
        def show
          send_pdf(@invoice, ::Invoices::Pdf.invoice(@invoice))
        end

        # GET /api/v1/orders/:order_id/credit_notes, oldest first
        def credit_notes
          credit_notes = @invoice ? @invoice.credit_notes.order(:id) : []
          render_success({ credit_notes: credit_notes.map { |credit_note| serialize(credit_note) } },
                         'Credit notes retrieved successfully')
        end

        # GET /api/v1/orders/:order_id/credit_notes/:id
        def credit_note
          credit_note = @invoice&.credit_notes&.find_by(id: params[:id])
          return render_error('Credit note not found', :not_found) unless credit_note

          send_pdf(credit_note, ::Invoices::Pdf.credit_note(credit_note))
        end

        private

        # Another customer's order answers 404, not 403, so its existence is not confirmed.
        def set_invoice
          order = policy_scope(Order).find_by(id: params[:order_id])
          return render_error('Order not found', :not_found) unless order

          @invoice = order.invoice
          render_error('This order has no invoice', :not_found) if action_name == 'show' && @invoice.nil?
        end

        def send_pdf(document, pdf)
          send_data(pdf, filename: "#{document.number}.pdf", type: 'application/pdf', disposition: 'inline')
        end

        def serialize(credit_note)
          {
            id: credit_note.id,
            number: credit_note.number,
            invoice_number: @invoice.number,
            amount: credit_note.amount,
            tax_amount: credit_note.tax_amount,
            voided_at: credit_note.voided_at,
            created_at: credit_note.created_at
          }
        end
      end
    end
  end
end
