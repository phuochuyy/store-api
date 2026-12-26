# frozen_string_literal: true

module Carts
  # Reminds a customer, once, of a cart they left: in the app, and by email if they turned emails on.
  # The cart stays active, so they find it as they left it.
  class ReminderService
    LEFT_FOR = 24.hours
    # Older carts are left in peace. It also keeps the first run from writing to everyone at once.
    FORGOTTEN_AFTER = 7.days

    class << self
      def due
        Cart.left_during(FORGOTTEN_AFTER.ago..LEFT_FOR.ago).where(reminded_at: nil)
      end

      # A cart with nothing left to buy is looked at again the next day.
      # @return [Boolean] Whether the customer was reminded
      def remind(cart)
        cart.with_lock do
          next false unless due.exists?(cart.id) && cart.cart_items.for_sale.exists?

          cart.update!(reminded_at: Time.current)
          DomainEvent.publish('cart_left', { cart_id: cart.id, user: customer(cart.user), items: items(cart) })
          true
        end
      end

      private

      def customer(user)
        user.slice(:id, :name, :email).merge(wants_email: user.email_notifications_enabled?)
      end

      # What can still be bought.
      def items(cart)
        cart.cart_items.for_sale.includes(:product, :product_variant).order(:id).map do |item|
          { name: [item.product.name, item.product_variant&.name].compact.join(' - '), quantity: item.quantity }
        end
      end
    end
  end
end
