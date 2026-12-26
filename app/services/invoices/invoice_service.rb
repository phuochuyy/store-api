# frozen_string_literal: true

module Invoices
  class InvoiceService
    class << self
      # Called in the transaction that marks the order paid.
      def issue(order, payment)
        Invoice.create!(order: order, payment: payment, currency: order.currency, total_amount: order.total_amount,
                        tax_amount: order.tax_amount || 0, content: content(order, payment))
      end

      private

      def content(order, payment)
        {
          seller: seller,
          customer: { name: order.customer_name, email: order.customer_email, address: order.shipping_address_lines },
          lines: order.order_items.includes(:product, :product_variant).order(:id).map { |item| line(item) },
          subtotal: order.subtotal_amount,
          discount: order.discount_amount || 0,
          shipping: order.shipping_cost || 0,
          tax_rate: order.tax_rate_value,
          payment_method: payment.payment_method.name
        }
      end

      def seller
        { name: ENV.fetch('SHOP_NAME', 'Store API'), address: ENV.fetch('SHOP_ADDRESS', nil),
          tax_id: ENV.fetch('SHOP_TAX_ID', nil) }
      end

      def line(item)
        { description: [item.product.name, item.product_variant&.name].compact.join(' - '),
          quantity: item.quantity, unit_price: item.unit_price, total: item.total_price }
      end
    end
  end
end
