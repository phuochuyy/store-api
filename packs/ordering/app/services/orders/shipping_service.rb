# frozen_string_literal: true

module Orders
  class ShippingService
    class << self
      # Ship an order
      # @param order [Order] The order to ship
      # @param shipped_by [User] The user shipping the order
      # @param tracking_number [String] Tracking number for the shipment
      # @param carrier [String] Shipping carrier name
      # @return [Hash] Result with success status and details
      def ship_order(order, shipped_by, tracking_number: nil, carrier: nil)
        return { success: false, error: 'Order not found' } unless order
        return { success: false, error: 'User not found' } unless shipped_by

        # Locked, so that this cannot overwrite a cancellation made at the same moment.
        validation_result = nil
        order.with_lock do
          validation_result = validate_order_for_shipping(order)
          next unless validation_result[:success]

          order.update!(
            status: 'shipped',
            shipped_at: Time.current,
            tracking_number: tracking_number,
            carrier: carrier
          )

          Events.publish('order_shipped', order, by: shipped_by, tracking_number: tracking_number, carrier: carrier,
                                                 shipped_at: order.shipped_at)

          # Log the shipping action
          Rails.logger.info "Order #{order.id} shipped by user #{shipped_by.id}. " \
                            "Tracking: #{tracking_number}, Carrier: #{carrier}"
        end
        return validation_result unless validation_result[:success]

        { success: true, message: 'Order shipped successfully' }
      rescue StandardError => e
        ErrorReport.answer(e, 'Failed to ship order')
      end

      private

      # @param order [Order] The order to validate
      # @return [Hash] Validation result
      def validate_order_for_shipping(order)
        return { success: false, error: 'Order not found' } unless order

        unless order.can_be_shipped?
          return {
            success: false,
            error: 'Order cannot be shipped',
            details: "Order is currently #{order.status}. Only confirmed orders can be shipped."
          }
        end

        if order.order_items.empty?
          return {
            success: false,
            error: 'Order cannot be shipped',
            details: 'Order has no items'
          }
        end

        { success: true }
      end
    end
  end
end
