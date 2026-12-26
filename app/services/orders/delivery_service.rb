# frozen_string_literal: true

module Orders
  class DeliveryService
    class << self
      # Deliver an order
      # @param order [Order] The order to deliver
      # @param delivered_by [User] The user delivering the order
      # @param delivery_notes [String] Notes about the delivery
      # @param delivery_signature [String] Delivery signature/confirmation
      # @return [Hash] Result with success status and details
      def deliver_order(order, delivered_by, delivery_notes: nil, delivery_signature: nil)
        return { success: false, error: 'Order not found' } unless order
        return { success: false, error: 'User not found' } unless delivered_by

        # Locked, so that this cannot overwrite a cancellation made at the same moment.
        validation_result = nil
        order.with_lock do
          validation_result = validate_order_for_delivery(order)
          next unless validation_result[:success]

          order.update!(
            status: 'delivered',
            delivered_at: Time.current,
            delivery_notes: delivery_notes,
            delivery_signature: delivery_signature
          )

          Notifier.delivered(order, by: delivered_by)

          # Log the delivery action
          Rails.logger.info "Order #{order.id} delivered by user #{delivered_by.id}. Notes: #{delivery_notes}"
        end
        return validation_result unless validation_result[:success]

        { success: true, message: 'Order delivered successfully' }
      rescue StandardError => e
        Rails.logger.error "Order delivery error: #{e.message}"
        Rails.logger.error e.backtrace.join("\n")

        { success: false, error: 'Failed to deliver order', details: e.message }
      end

      private

      # @param order [Order] The order to validate
      # @return [Hash] Validation result
      def validate_order_for_delivery(order)
        return { success: false, error: 'Order not found' } unless order

        unless order.can_be_delivered?
          return {
            success: false,
            error: 'Order cannot be delivered',
            details: "Order is currently #{order.status}. Only shipped orders can be delivered."
          }
        end

        if order.order_items.empty?
          return {
            success: false,
            error: 'Order cannot be delivered',
            details: 'Order has no items'
          }
        end

        { success: true }
      end
    end
  end
end
