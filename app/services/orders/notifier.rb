# frozen_string_literal: true

module Orders
  # Tells people what happened to an order, its payment or a return: the customer in the app and by email, the
  # administrators in the app. The words are in config/locales/en.yml, under order_updates.
  #
  # Call it inside the transaction that makes the change. In-app notifications are part of it, and emails are
  # only queued once it has committed. An email that cannot be queued never fails the change itself.
  class Notifier
    class << self
      def placed(order)
        tell_customer(order, 'order_placed')
      end

      def paid(order)
        tell_customer(order, 'payment_received', amount: order.money(order.total_amount))
      end

      def confirmed(order, by:)
        details = { confirmed_by: by.name, confirmed_at: order.confirmed_at.iso8601 }
        tell_customer(order, 'order_confirmed', details: details, email: false)
        tell_admins(order, 'order_confirmed_admin', by: by, details: details)
      end

      def shipped(order, by:)
        details = { tracking_number: order.tracking_number, carrier: order.carrier,
                    shipped_at: order.shipped_at.iso8601, shipped_by: by.name }
        tracking = "Tracking number: #{order.tracking_number}" if order.tracking_number.present?
        tell_customer(order, 'order_shipped', details: details, tracking: tracking)
        tell_admins(order, 'order_shipped_admin', by: by, details: details)
      end

      def delivered(order, by:)
        details = { delivered_at: order.delivered_at.iso8601, delivered_by: by.name,
                    delivery_notes: order.delivery_notes }
        tell_customer(order, 'order_delivered', details: details)
        tell_admins(order, 'order_delivered_admin', by: by, details: details)
      end

      # @param by [User, nil] nil when the order expired. The administrators only hear of orders that somebody
      #   cancelled: many customers never pay.
      def cancelled(order, by:)
        details = { cancelled_by: by&.name, cancelled_at: order.cancelled_at.iso8601,
                    reason: order.cancellation_reason }
        because = "Reason: #{order.cancellation_reason}" if order.cancellation_reason.present?
        tell_customer(order, 'order_cancelled', details: details, reason: because)
        tell_admins(order, 'order_cancelled_admin', by: by, details: details, reason: because) if by
      end

      def refunded(refund)
        order = refund.payment.order
        tell_customer(order, 'order_refunded', details: { refund_id: refund.id },
                                               amount: order.money(refund.amount))
      end

      # The customer is not told: an administrator has to send the money again first.
      def refund_failed(refund)
        order = refund.payment.order
        tell_admins(order, 'refund_failed_admin', details: { refund_id: refund.id, payment_id: refund.payment_id },
                                                  amount: order.money(refund.amount),
                                                  reason: "Reason: #{refund.failure_reason}")
      end

      def return_approved(return_request)
        tell_about_return(return_request, 'return_approved')
      end

      def return_rejected(return_request)
        tell_about_return(return_request, 'return_rejected', reason: "Reason: #{return_request.rejection_reason}")
      end

      def return_completed(return_request)
        tell_about_return(return_request, 'return_completed')
      end

      private

      def tell_about_return(return_request, type, **words)
        tell_customer(return_request.order, type, details: { return_request_id: return_request.id }, **words)
      end

      # An order can belong to nobody in the app, but it always has an email address.
      def tell_customer(order, type, details: {}, email: true, **words)
        text = words_for(order, type, words)
        notify(order.user, order, type, text, details) if order.user
        send_email(order, type, text) if email
      end

      def tell_admins(order, type, by: nil, details: {}, **words)
        text = words_for(order, type, words.merge(by: by&.name))
        details = details.merge(customer_name: order.customer_name, total_amount: order.total_amount)
        User.admin.where.not(id: by&.id).find_each { |admin| notify(admin, order, type, text, details) }
      end

      # @return [Array<String>] title and message
      def words_for(order, type, words)
        words = { id: order.id, tracking: nil, reason: nil, amount: nil, by: nil, **words }
        %w[title message].map { |part| I18n.t("order_updates.#{type}.#{part}", **words).squish }
      end

      def notify(user, order, type, text, details)
        title, message = text
        Notification.create!(user: user, notification_type: type, title: title, message: message.truncate(1000),
                             metadata: { order_id: order.id }.merge(details))
      end

      def send_email(order, type, text)
        ActiveRecord.after_all_transactions_commit do
          OrderMailer.order_update(order, type, *text).deliver_later
        rescue StandardError => e
          Rails.logger.error "The #{type} email of order #{order.id} was not queued: #{e.class}: #{e.message}"
          Sentry.capture_exception(e)
        end
      end
    end
  end
end
