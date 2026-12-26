# frozen_string_literal: true

module Returns
  class ReturnProcessingService
    class << self
      # Create a return request
      # @param order [Order] The order to return
      # @param user [User] The user requesting return
      # @param return_items_params [Array<Hash>] Items to return
      # @param reason [String] Reason for return
      # @param return_type [String] 'refund' or 'exchange'
      # @return [Hash] Result with success status and return request
      def create_return_request(order, user, return_items_params, reason:, return_type: 'refund')
        return { success: false, error: 'Order not found' } unless order
        return { success: false, error: 'User not found' } unless user
        return { success: false, error: 'Order does not belong to user' } unless order.user_id == user.id
        return { success: false, error: 'Return items are required' } if return_items_params.blank?

        # Validate order can be returned
        validation_result = validate_order_for_return(order)
        return validation_result unless validation_result[:success]

        # Locked, so that two requests sent together cannot return the same item twice.
        order.with_lock do
          return_request = ReturnRequest.create!(
            order: order,
            user: user,
            reason: reason,
            return_type: return_type,
            status: 'pending'
          )

          # Create return items
          return_items_params.each do |item_params|
            create_return_item(return_request, item_params)
          end

          # Calculate total refund amount
          return_request.update!(refund_amount: return_request.calculate_refund_amount)

          {
            success: true,
            return_request: return_request,
            message: 'Return request created successfully'
          }
        end
      rescue ActiveRecord::RecordInvalid => e
        {
          success: false,
          error: 'Failed to create return request',
          details: e.record.errors.full_messages
        }
      rescue StandardError => e
        Rails.logger.error "Return request creation error: #{e.message}"
        Rails.logger.error e.backtrace.join("\n")
        {
          success: false,
          error: 'Failed to create return request',
          details: e.message
        }
      end

      # @return [Boolean] false when the return is not waiting for a decision
      def approve(return_request, admin_notes: nil)
        return_request.with_lock do
          return_request.approve!(admin_notes: admin_notes).tap do |approved|
            Orders::Notifier.return_approved(return_request) if approved
          end
        end
      end

      # @return [Boolean] false when the return is not waiting for a decision
      def reject(return_request, rejection_reason)
        return_request.with_lock do
          return_request.reject!(rejection_reason).tap do |rejected|
            Orders::Notifier.return_rejected(return_request) if rejected
          end
        end
      end

      # Process an approved return request
      # @param return_request [ReturnRequest] The return request to process
      # @param processed_by [User] Admin user processing the return
      # @return [Hash] Result with success status
      def process_return(return_request, processed_by: nil)
        return { success: false, error: 'Return request not found' } unless return_request

        settlement = nil
        # Locked, so that two requests sent together cannot restock the items twice.
        return_request.with_lock do
          next unless return_request.approved?

          return_request.update!(status: 'processing')

          # Restore stock for returned items
          return_request.return_items.each do |return_item|
            restore_stock(return_item)
          end

          # Refund the returned items when the return asks for money back
          settlement = prepare_refund(return_request)

          # Mark as completed
          return_request.complete!
          Orders::Notifier.return_completed(return_request)
        end
        return { success: false, error: 'Return request must be approved' } unless settlement

        refund_note = Payments::OrderRefundService.finish(settlement)
        {
          success: true,
          message: ['Return processed successfully', refund_note].compact.join('; '),
          return_request: return_request
        }
      rescue Payments::OrderRefundService::RefundError => e
        { success: false, error: e.message }
      rescue StandardError => e
        Rails.logger.error "Return processing error: #{e.message}"
        Rails.logger.error e.backtrace.join("\n")
        {
          success: false,
          error: 'Failed to process return',
          details: e.message
        }
      end

      private

      def validate_order_for_return(order)
        # Check if order is eligible for return (typically within 30 days)
        return { success: false, error: 'Order cannot be returned' } unless order.can_be_returned?

        # Check if order has been delivered
        return { success: false, error: 'Order must be delivered before return' } unless order.delivered?

        { success: true }
      end

      def create_return_item(return_request, item_params)
        p = if item_params.respond_to?(:to_unsafe_h)
              item_params.to_unsafe_h
            else
              item_params.to_h
            end
        params = p.with_indifferent_access
        order_item = OrderItem.find(params[:order_item_id])
        return unless order_item.order_id == return_request.order_id

        ReturnItem.create!(
          return_request: return_request,
          order_item: order_item,
          quantity: params[:quantity].to_i,
          reason: params[:reason],
          condition: params[:condition] || 'unopened'
        )
      end

      def restore_stock(return_item)
        order_item = return_item.order_item
        product = order_item.product
        variant = order_item.product_variant

        if variant
          variant.add_stock(return_item.quantity, reason: 'return_processed')
        else
          product.add_stock(return_item.quantity, reason: 'return_processed')
        end
      end

      def prepare_refund(return_request)
        return Payments::OrderRefundService::Settlement.new unless return_request.return_type == 'refund'

        Payments::OrderRefundService.prepare_return(return_request)
      end
    end
  end
end
