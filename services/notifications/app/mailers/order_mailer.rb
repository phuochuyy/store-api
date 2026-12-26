# The words come from the Announcer.
class OrderMailer < ApplicationMailer
  # @param event [Event] Not its content: the arguments of a job are written to the log.
  # @param type [String] The notification type. Some emails show more than the message, see the template.
  def order_update(event, type, title, message)
    @data = event.data
    @order = @data[:order]
    @type = type
    @title = title
    @message = message

    mail(to: @order[:customer_email], subject: "#{title} - Store API")
  end
end
