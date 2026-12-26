# frozen_string_literal: true

module Notifications
  # Tells people what happened to an order, its payment or a return: the customer in the app and by email, the
  # administrators in the app. The words are in config/locales/en.yml, under order_updates.
  #
  # It hears of it from a DomainEvent, and there is one method for each. All it knows is in the event, so it needs
  # nothing from the package that published it.
  class OrderUpdates
    # Runs in the transaction of the delivery: in-app notifications are saved once. An email that cannot be queued
    # raises, and the event comes back later.
    def self.handle(event)
      new(event).public_send(event.name)
    end

    def initialize(event)
      @event = event
      @data = event.payload.deep_symbolize_keys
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
      tell_admins('order_confirmed_admin', details: details)
    end

    def order_shipped
      number = @data[:tracking_number].presence
      details = { tracking_number: number, carrier: @data[:carrier], shipped_at: @data[:shipped_at],
                  shipped_by: @by[:name] }
      tell_customer('order_shipped', details: details, tracking: number && "Tracking number: #{number}")
      tell_admins('order_shipped_admin', details: details)
    end

    def order_delivered
      details = { delivered_at: @data[:delivered_at], delivered_by: @by[:name],
                  delivery_notes: @data[:delivery_notes] }
      tell_customer('order_delivered', details: details)
      tell_admins('order_delivered_admin', details: details)
    end

    # Nobody did it when the order expired. The administrators only hear of orders that somebody cancelled: many
    # customers never pay.
    def order_cancelled
      details = { cancelled_by: @by&.fetch(:name), cancelled_at: @data[:cancelled_at], reason: @data[:reason] }
      tell_customer('order_cancelled', details: details, reason: because(@data[:reason]))
      tell_admins('order_cancelled_admin', details: details, reason: because(@data[:reason])) if @by
    end

    def refund_succeeded
      refund = @data[:refund]
      tell_customer('order_refunded', details: { refund_id: refund[:id] }, amount: money(refund[:amount]))
    end

    # The customer is not told: an administrator has to send the money again first.
    def refund_failed
      refund = @data[:refund]
      tell_admins('refund_failed_admin', details: { refund_id: refund[:id], payment_id: refund[:payment_id] },
                                         amount: money(refund[:amount]), reason: because(refund[:failure_reason]))
    end

    def return_approved = tell_about_return
    def return_rejected = tell_about_return
    def return_completed = tell_about_return

    private

    def tell_about_return
      return_request = @data[:return_request]
      tell_customer(@event.name, details: { return_request_id: return_request[:id] },
                                 reason: because(return_request[:rejection_reason]))
    end

    # An order can belong to nobody in the app, but it always has an email address.
    def tell_customer(type, details: {}, email: true, **words)
      text = words_for(type, words)
      customer = User.find_by(id: @order[:user_id])
      notify(customer, type, text, details) if customer
      OrderMailer.order_update(@event, type, *text).deliver_later if email
    end

    # All but the one who did it.
    def tell_admins(type, details: {}, **words)
      text = words_for(type, words.merge(by: @by&.fetch(:name)))
      details = details.merge(@order.slice(:customer_name, :total_amount))
      User.admin.where.not(id: @by&.fetch(:id)).find_each { |admin| notify(admin, type, text, details) }
    end

    # @return [Array<String>] title and message
    def words_for(type, words)
      words = { id: @order[:id], tracking: nil, reason: nil, amount: nil, by: nil, **words }
      %w[title message].map { |part| I18n.t("order_updates.#{type}.#{part}", **words).squish }
    end

    def notify(user, type, text, details)
      title, message = text
      Notification.create!(user: user, notification_type: type, title: title, message: message.truncate(1000),
                           metadata: { order_id: @order[:id] }.merge(details))
    end

    def because(reason)
      "Reason: #{reason}" if reason.present?
    end

    def money(amount)
      ActiveSupport::NumberHelper.number_to_currency(amount, format: "%n #{@order[:currency]}")
    end
  end
end
