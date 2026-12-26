class CartMailer < ApplicationMailer
  helper OrderMailerHelper

  # Sends nothing when the customer ordered or emptied the cart while the email was queued.
  def reminder(cart)
    @user = cart.user
    @items = cart.cart_items.for_sale.includes(:product, :product_variant).order(:id)
    return unless cart.active? && @items.any?

    mail(to: @user.email, subject: "#{I18n.t('cart_reminder.title')} - Store API")
  end
end
