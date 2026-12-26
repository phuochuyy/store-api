# Tells people what happened in the store: the customer in the app and by email, the administrators in the app.
# There is one public method for each event. The words are in config/locales/en.yml.
class Announcer
  # For a cart_left that comes late, because something was down: they may have ordered since.
  REMINDER_IS_LATE = 6.hours

  def self.announce(event)
    new(event).public_send(event.name)
  end

  def self.knows?(name)
    public_method_defined?(name.to_s, false)
  end

  def initialize(event)
    @event = event
    @data = event.data
    @order = @data[:order]
    @by = @data[:by]
  end

  def order_placed
    tell_customer('order_placed')
  end

  def order_paid
    tell_customer('payment_received', amount: money(@order[:total_amount]))
  end

  def order_confirmed
    details = { confirmed_by: @by[:name], confirmed_at: @data[:confirmed_at] }
    tell_customer('order_confirmed', details: details, email: false)
    tell_admins_of_order('order_confirmed_admin', details: details)
  end

  def order_shipped
    number = @data[:tracking_number].presence
    details = { tracking_number: number, carrier: @data[:carrier], shipped_at: @data[:shipped_at],
                shipped_by: @by[:name] }
    tell_customer('order_shipped', details: details, tracking: number && "Tracking number: #{number}")
    tell_admins_of_order('order_shipped_admin', details: details)
  end

  def order_delivered
    details = { delivered_at: @data[:delivered_at], delivered_by: @by[:name],
                delivery_notes: @data[:delivery_notes] }
    tell_customer('order_delivered', details: details)
    tell_admins_of_order('order_delivered_admin', details: details)
  end

  # Nobody did it when the order expired. The administrators only hear of orders that somebody cancelled: many
  # customers never pay.
  def order_cancelled
    details = { cancelled_by: @by&.fetch(:name), cancelled_at: @data[:cancelled_at], reason: @data[:reason] }
    tell_customer('order_cancelled', details: details, reason: because(@data[:reason]))
    tell_admins_of_order('order_cancelled_admin', details: details, reason: because(@data[:reason])) if @by
  end

  def refund_succeeded
    refund = @data[:refund]
    tell_customer('order_refunded', details: { refund_id: refund[:id] }, amount: money(refund[:amount]))
  end

  # The customer is not told: an administrator has to send the money again first.
  def refund_failed
    refund = @data[:refund]
    details = { refund_id: refund[:id], payment_id: refund[:payment_id] }
    tell_admins_of_order('refund_failed_admin', details: details, amount: money(refund[:amount]),
                                                reason: because(refund[:failure_reason]))
  end

  def return_approved = tell_about_return
  def return_rejected = tell_about_return
  def return_completed = tell_about_return

  def review_approved = tell_about_review
  def review_rejected = tell_about_review

  def stock_alert_raised
    alert = @data[:stock_alert]
    text = words_for('stock_alert', product: alert[:product_name], text: alert[:message])
    tell_admins('stock_alert', text, stock_alert_id: alert[:id], **alert.except(:id, :message))
  end

  # By email too, if they turned that on.
  def cart_left
    return if @event.occurred_at < REMINDER_IS_LATE.ago

    user = @data[:user]
    notify(user[:id], 'cart_reminder', words_for('cart_reminder'), cart_id: @data[:cart_id])
    CartMailer.reminder(@event).deliver_later if user[:wants_email]
  end

  private

  def tell_about_return
    return_request = @data[:return_request]
    tell_customer(@event.name, details: { return_request_id: return_request[:id] },
                               reason: because(return_request[:rejection_reason]))
  end

  def tell_about_review
    review = @data[:review]
    notify(review[:user_id], @event.name, words_for(@event.name, product: review[:product_name]),
           review_id: review[:id])
  end

  # An order can belong to nobody in the app, but it always has an email address.
  def tell_customer(type, details: {}, email: true, **words)
    text = words_for(type, **words)
    notify(@order[:user_id], type, text, order_id: @order[:id], **details) if @order[:user_id]
    OrderMailer.order_update(@event, type, *text).deliver_later if email
  end

  def tell_admins_of_order(type, details: {}, **words)
    tell_admins(type, words_for(type, by: @by&.fetch(:name), **words),
                order_id: @order[:id], **details, **@order.slice(:customer_name, :total_amount))
  end

  # All but the one who did it.
  def tell_admins(type, text, details)
    (@event.admin_ids - [@by&.fetch(:id)]).each { |id| notify(id, type, text, details) }
  end

  # @return [Array<String>] title and message
  def words_for(type, **words)
    words = { id: @order&.fetch(:id), tracking: nil, reason: nil, amount: nil, by: nil, **words }
    %w[title message].map { |part| I18n.t("announcements.#{type}.#{part}", **words).squish }
  end

  def notify(user_id, type, text, details)
    title, message = text
    Notification.create!(user_id: user_id, notification_type: type, title: title.truncate(255),
                         message: message.truncate(1000), metadata: details)
  end

  def because(reason)
    "Reason: #{reason}" if reason.present?
  end

  def money(amount)
    ActiveSupport::NumberHelper.number_to_currency(amount, format: "%n #{@order[:currency]}")
  end
end
