# frozen_string_literal: true

require 'prawn'
require 'prawn/table'

module Invoices
  # Draws an invoice or a credit note from what is stored in the invoice. The font covers Latin (Vietnamese
  # included), Greek and Cyrillic; other scripts, such as Chinese, come out as empty boxes.
  class Pdf
    FONTS = Rails.root.join('vendor/fonts')
    GREY = 'DDDDDD'

    class << self
      def invoice(invoice)
        new(invoice).invoice
      end

      def credit_note(credit_note)
        new(credit_note.invoice).credit_note(credit_note)
      end
    end

    def initialize(invoice)
      @invoice = invoice
      @content = invoice.content.deep_symbolize_keys
      @pdf = Prawn::Document.new(page_size: 'A4', margin: 50)
      @pdf.font_families.update('DejaVu' => { normal: FONTS.join('DejaVuSans.ttf').to_s,
                                              bold: FONTS.join('DejaVuSans-Bold.ttf').to_s })
      @pdf.font('DejaVu', size: 9)
    end

    # @return [String] The PDF file
    def invoice
      heading('Invoice', @invoice.number, @invoice.created_at)
      parties
      lines
      totals
      note("Paid by #{@content[:payment_method]}.")
      @pdf.render
    end

    # @return [String] The PDF file
    def credit_note(credit_note)
      heading('Credit note', credit_note.number, credit_note.created_at)
      note("VOID since #{credit_note.voided_at.to_date.iso8601}: the refund did not go through.") if credit_note.void?
      parties
      amounts([['Tax included', credit_note.tax_amount], ['Refunded', credit_note.amount]])
      note("Corrects invoice #{@invoice.number} of #{@invoice.created_at.to_date.iso8601}.")
      @pdf.render
    end

    private

    def heading(title, number, date)
      @pdf.text(title, size: 20, style: :bold)
      @pdf.move_down(8)
      @pdf.text("Number: #{number}\nDate: #{date.to_date.iso8601}\nOrder: ##{@invoice.order_id}", leading: 3)
      @pdf.move_down(20)
    end

    def parties
      cells = [%w[From To], [seller.compact_blank.join("\n"), customer.compact_blank.join("\n")]]
      @pdf.table(cells, width: @pdf.bounds.width, column_widths: { 0 => @pdf.bounds.width / 2 },
                        cell_style: { borders: [], padding: [2, 10, 2, 0], leading: 3 }) { row(0).font_style = :bold }
      @pdf.move_down(20)
    end

    def seller
      name, address, tax_id = @content[:seller].values_at(:name, :address, :tax_id)
      [name, address, ("Tax ID: #{tax_id}" if tax_id.present?)]
    end

    def customer
      name, address, email = @content[:customer].values_at(:name, :address, :email)
      [name, *address, email].uniq # the address often starts with the same name
    end

    def lines
      rows = @content[:lines].map do |line|
        [line[:description], line[:quantity].to_s, money(line[:unit_price]), money(line[:total])]
      end
      @pdf.table([%w[Item Quantity Price Total], *rows],
                 header: true, width: @pdf.bounds.width, column_widths: { 1 => 60, 2 => 100, 3 => 100 },
                 cell_style: { borders: [:bottom], border_color: GREY, padding: [6, 4] }) do
        row(0).font_style = :bold
        columns(1..3).align = :right
      end
      @pdf.move_down(10)
    end

    def totals
      tax = @content[:tax_rate] ? "Tax (#{@content[:tax_rate].to_d.to_s('F').sub(/\.0+\z/, '')}%)" : 'Tax'
      extras = [['Discount', -@content[:discount].to_d], ['Shipping', @content[:shipping].to_d],
                [tax, @invoice.tax_amount]].reject { |_, amount| amount.zero? }
      amounts([['Subtotal', @content[:subtotal]], *extras, ['Total', @invoice.total_amount]])
    end

    # The last amount is the one that counts.
    def amounts(rows)
      @pdf.table(rows.map { |label, amount| [label, money(amount)] },
                 position: :right, column_widths: [120, 100],
                 cell_style: { borders: [], padding: [3, 4] }) do
        column(1).align = :right
        row(-1).font_style = :bold
      end
      @pdf.move_down(20)
    end

    def note(text)
      @pdf.text(text)
      @pdf.move_down(10)
    end

    def money(amount)
      @invoice.order.money(amount)
    end
  end
end
