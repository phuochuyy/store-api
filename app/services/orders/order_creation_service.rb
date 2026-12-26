# frozen_string_literal: true

module Orders
  class OrderCreationService
    # The customer asked for something that cannot be ordered.
    class Refused < StandardError; end

    class << self
      # @param order_params [Hash] Order parameters
      # @param order_items_params [Array<Hash>] Order items parameters
      # @param notify [Boolean] Tells the customer. Checkout does it itself, once it has added shipping and tax
      # @return [Hash] Result with success status and order information
      def create_order(order_params, order_items_params = [], notify: false)
        # Perform order creation in transaction to ensure data consistency
        ActiveRecord::Base.transaction do
          order = build_and_save_order(order_params)
          process_order_items(order, order_items_params) if order_items_params.present?

          order.update_total_amount
          Notifier.placed(order) if notify

          build_success_response(order)
        end
      rescue ActiveRecord::RecordInvalid => e
        handle_validation_error(e)
      rescue Refused, ActiveRecord::RecordNotFound => e
        failure(e)
      rescue StandardError => e
        handle_general_error(e)
      end

      private

      def build_and_save_order(order_params)
        order = Order.new(order_params)
        raise ActiveRecord::RecordInvalid, order unless order.save

        order
      end

      def process_order_items(order, order_items_params)
        order_items_params.each do |item_params|
          add_order_item(order, item_params)
        end
      end

      def add_order_item(order, item_params)
        product = Product.find(item_params[:product_id])
        quantity = item_params[:quantity].to_i
        variant, error = Products::VariantSelectionService.resolve(product, item_params[:product_variant_id])
        raise Refused, "#{product.name}: #{error}" if error

        # Validate stock availability (check variant stock if variant exists, otherwise product stock)
        validate_stock_availability(product, variant, quantity)

        create_order_item(order, product, variant, quantity)
        reduce_stock(product, variant, quantity, order)
      end

      def validate_stock_availability(product, variant, quantity)
        if variant
          return unless variant.stock_quantity < quantity

          error_message = "Insufficient stock for variant #{variant.name}. " \
                          "Available: #{variant.stock_quantity}, Requested: #{quantity}"
          raise Refused, error_message
        else
          return unless product.stock_quantity < quantity

          error_message = "Insufficient stock for product #{product.name}. " \
                          "Available: #{product.stock_quantity}, Requested: #{quantity}"
          raise Refused, error_message
        end
      end

      def create_order_item(order, product, variant, quantity)
        unit_price = variant ? variant.price : product.price
        order.order_items.create!(
          product: product,
          product_variant: variant,
          quantity: quantity,
          unit_price: unit_price
        )
      end

      def reduce_stock(product, variant, quantity, order)
        if variant
          result = variant.reduce_stock(quantity, reason: 'order_created')
          raise StandardError, "Failed to reduce stock for variant #{variant.name}" unless result
        else
          result = product.reduce_stock(quantity, reason: 'order_created', reference: order)
          raise StandardError, "Failed to reduce stock for product #{product.name}" unless result
        end
      end

      def build_success_response(order)
        {
          success: true,
          order: order,
          message: 'Order created successfully'
        }
      end

      def handle_validation_error(exception)
        Rails.logger.error "Order creation validation error: #{exception.message}"
        {
          success: false,
          error: 'Failed to create order',
          details: exception.record.errors.full_messages
        }
      end

      def handle_general_error(exception)
        ErrorReport.call(exception, 'Order creation error')
        failure(exception)
      end

      def failure(exception)
        {
          success: false,
          error: 'Failed to create order',
          details: exception.message
        }
      end
    end
  end
end
