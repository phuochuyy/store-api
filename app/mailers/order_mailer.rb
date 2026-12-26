# Sent by Orders::Notifier, which chooses the words.
class OrderMailer < ApplicationMailer
  helper OrderMailerHelper

  # @param type [String] The notification type. Some emails show more than the message, see the template.
  def order_update(order, type, title, message)
    @order = order
    @type = type
    @title = title
    @message = message
    @items = order.order_items.includes(:product, :product_variant) if type == 'order_placed'

    mail(to: order.customer_email, subject: "#{title} - Store API")
  end
end
