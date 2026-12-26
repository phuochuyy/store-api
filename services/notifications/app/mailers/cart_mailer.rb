class CartMailer < ApplicationMailer
  # @param event [Event] cart_left
  def reminder(event)
    @user = event.data[:user]
    @items = event.data[:items]

    mail(to: @user[:email], subject: "#{I18n.t('announcements.cart_reminder.title')} - Store API")
  end
end
