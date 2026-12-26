# frozen_string_literal: true

module Orders
  class OrderCancellationService
    class << self
      # Cancel an order
      # @param order [Order] The order to cancel
      # @param cancelled_by [User] The user cancelling the order
      # @param reason [String] Reason for cancellation
      # @return [Hash] Result with success status and details
      def cancel_order(order, cancelled_by, reason = nil)
        return { success: false, error: 'Order not found' } unless order
        return { success: false, error: 'User not found' } unless cancelled_by

        cancel(order, cancelled_by, reason)
      end

      # Cancels an order that was not paid in time, unless that has changed meanwhile.
      # @return [Hash] Result with success status and details
      def expire_order(order)
        cancel(order, nil, 'It was not paid in time') do
          { success: false, error: 'Order has not expired' } unless OrderExpiryService.expired.exists?(order.id)
        end
      end

      private

      # @param cancelled_by [User, nil] nil when nobody did, because the order expired
      # @yieldreturn [Hash, nil] Under the order's lock: a reason to leave the order alone
      def cancel(order, cancelled_by, reason)
        # Stock and the discount's use go back with the cancellation, or none do. The order is locked, so
        # that two requests sent together cannot give them back twice.
        validation_result = settlement = nil
        order.with_lock do
          validation_result = (yield if block_given?) || validate_order_for_cancellation(order)
          next unless validation_result[:success]

          restore_stock_quantities(order)
          order.release_discount_use!
          settlement = Payments::OrderRefundService.prepare_cancellation(order)

          order.update!(
            status: 'cancelled',
            cancelled_at: Time.current,
            cancellation_reason: reason
          )

          create_cancellation_notification(order, cancelled_by, reason)

          # Log the cancellation action
          by = cancelled_by ? "user #{cancelled_by.id}" : 'the expiry job'
          Rails.logger.info "Order #{order.id} cancelled by #{by}. Reason: #{reason}"
        end

        return validation_result unless settlement

        refund_note = Payments::OrderRefundService.finish(settlement)
        order.reload
        { success: true, message: ['Order cancelled successfully', refund_note].compact.join('; ') }
      rescue Payments::OrderRefundService::RefundError => e
        { success: false, error: e.message }
      rescue StandardError => e
        Rails.logger.error "Order cancellation error: #{e.message}"
        Rails.logger.error e.backtrace.join("\n")

        { success: false, error: 'Failed to cancel order', details: e.message }
      end

      # @param order [Order] The order to validate
      # @return [Hash] Validation result
      def validate_order_for_cancellation(order)
        return { success: false, error: 'Order not found' } unless order

        unless order.can_be_cancelled?
          return {
            success: false,
            error: 'Order cannot be cancelled',
            details: "Order is currently #{order.status}. Only pending, confirmed, or shipped orders can be cancelled."
          }
        end

        { success: true }
      end

      # Restore stock quantities for cancelled order
      # @param order [Order] The order being cancelled
      # Stock goes back to whatever was reduced at checkout: the variant if the item has one,
      # otherwise the product. A failed restore aborts the cancellation (the caller's transaction
      # rolls back) instead of silently losing inventory.
      def restore_stock_quantities(order)
        order.order_items.includes(:product, :product_variant).find_each do |item|
          restored = if item.product_variant
                       item.product_variant.add_stock(item.quantity, reason: 'order_cancelled')
                     else
                       item.product.add_stock(item.quantity, reason: 'order_cancelled', reference: order)
                     end
          raise StandardError, "Failed to restore stock for order item #{item.id}" unless restored

          Rails.logger.info "Restored #{item.quantity} units for order item #{item.id}"
        end
      end

      # The administrators only hear of orders that somebody cancelled: many customers never pay.
      # @param order [Order] The cancelled order
      # @param cancelled_by [User, nil] The user who cancelled the order
      # @param reason [String] Reason for cancellation
      def create_cancellation_notification(order, cancelled_by, reason)
        details = { order_id: order.id, cancelled_by: cancelled_by&.name, cancelled_at: Time.current.iso8601,
                    reason: reason }
        because = " Reason: #{reason}" if reason
        if order.user
          Notification.create!(
            user: order.user, notification_type: 'order_cancelled', title: 'Order Cancelled',
            message: "Your order ##{order.id} has been cancelled.#{because}", metadata: details
          )
        end
        return unless cancelled_by

        User.where(role: 'admin').where.not(id: cancelled_by.id).find_each do |admin|
          Notification.create!(
            user: admin, notification_type: 'order_cancelled_admin', title: 'Order Cancelled',
            message: "Order ##{order.id} has been cancelled by #{cancelled_by.name}.#{because}",
            metadata: details.merge(customer_name: order.customer_name, total_amount: order.total_amount)
          )
        end
      end
    end
  end
end
