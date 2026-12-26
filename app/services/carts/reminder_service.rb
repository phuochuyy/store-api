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
          Notification.create!(user: cart.user, notification_type: 'cart_reminder', metadata: { cart_id: cart.id },
                               title: I18n.t('cart_reminder.title'), message: I18n.t('cart_reminder.message'))
          # Last, inside the transaction: when it cannot be queued, the cart is tried again the next day.
          CartMailer.reminder(cart).deliver_later if cart.user.email_notifications_enabled?
          true
        end
      end
    end
  end
end
