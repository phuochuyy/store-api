# frozen_string_literal: true

module Orders
  # Publishes what happened to an order, or to its payment or a return, with the order as it is at that moment.
  # Call it inside the transaction that makes the change.
  class Events
    class << self
      # @param by [User, nil] The administrator who did it
      # @param data [Hash] What only this event has
      def publish(name, order, by: nil, **data)
        payload = { order: snapshot(order), **data }
        payload[:by] = { id: by.id, name: by.name } if by
        payload[:order].merge!(contents(order)) if name == 'order_placed'
        DomainEvent.publish(name, payload)
      end

      private

      def snapshot(order)
        order.slice(:id, :user_id, :customer_name, :customer_email, :currency, :total_amount)
      end

      def contents(order)
        items = order.order_items.includes(:product, :product_variant).map do |item|
          { name: [item.product.name, item.product_variant&.name].compact.join(' - '),
            quantity: item.quantity, total_price: item.total_price }
        end
        order.slice(:discount_amount, :shipping_cost, :tax_amount)
             .merge(items: items, shipping_address: order.shipping_address_lines)
      end
    end
  end
end
