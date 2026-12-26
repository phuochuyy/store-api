# frozen_string_literal: true

module Api
  module V1
    module Orders
      class OrdersController < Api::V1::BaseController
        # Authorized before the lookup, so a customer gets 403 on admin actions without the order being looked up.
        before_action -> { authorize!(action_name, Order) }, only: %i[create update destroy confirm cancel ship deliver]
        before_action :set_order,
                      only: %i[show update destroy confirm cancel ship deliver apply_discount remove_discount]
        before_action :reject_status_change, only: %i[update]
        skip_before_action :authenticate_user!, only: [:track]

        def index
          @orders = policy_scope(Order).recent
          @orders = paginate(@orders, page: params[:page], per_page: params[:per_page] || 10)

          render_success({
                           orders: @orders.map { |order| order_serializer(order) },
                           pagination: pagination_meta(@orders)
                         }, 'Orders retrieved successfully')
        end

        def show
          render_success({
                           order: order_serializer(@order),
                           order_items: @order.order_items.map { |item| order_item_serializer(item) }
                         }, 'Order retrieved successfully')
        end

        # An order placed by hand, e.g. by phone; customers order through POST /checkout. It belongs to
        # the customer in user_id, or to the admin without one, and has no shipping cost, tax or address.
        def create
          attrs = order_create_params.to_h.symbolize_keys
          attrs[:user_id] = attrs[:user_id].presence || current_user.id
          return render_error('Customer not found', :unprocessable_content) unless User.exists?(id: attrs[:user_id])

          result = ::Orders::OrderCreationService.create_order(attrs, params[:order_items], notify: true)

          if result[:success]
            render_success({ order: order_serializer(result[:order]) }, result[:message], :created)
          else
            render_error(result[:error], :unprocessable_content, Array(result[:details]))
          end
        end

        def update
          if @order.update(order_params)
            render_success({ order: order_serializer(@order) }, 'Order updated successfully')
          else
            render_error('Order could not be updated', :unprocessable_content, @order.errors.full_messages)
          end
        end

        def destroy
          if @order.destroy
            render_success(nil, 'Order deleted successfully')
          else
            render_error('Order could not be deleted', :unprocessable_content, @order.errors.full_messages)
          end
        end

        def confirm
          result = ::Orders::OrderConfirmationService.confirm_order(@order, current_user)

          if result[:success]
            render_success({ order: order_serializer(@order.reload) }, 'Order confirmed successfully')
          else
            render_error(result[:error], :unprocessable_content, Array(result[:details]).presence)
          end
        end

        def cancel
          result = ::Orders::OrderCancellationService.cancel_order(@order, current_user, params[:reason])

          if result[:success]
            render_success({ order: order_serializer(@order.reload) }, result[:message])
          else
            render_error(result[:error], :unprocessable_content, Array(result[:details]).presence)
          end
        end

        def ship
          result = ship_order_with_service
          render_ship_response(result)
        end

        def deliver
          result = deliver_order_with_service
          render_deliver_response(result)
        end

        # Public order tracking (no authentication required)
        def track
          tracking_number = params[:tracking_number]
          return render_error('Tracking number is required', :bad_request) if tracking_number.blank?

          @order = Order.find_by(tracking_number: tracking_number)
          return render_error('Order not found', :not_found) unless @order

          order_data = {
            id: @order.id,
            status: @order.status,
            tracking_number: @order.tracking_number,
            carrier: @order.carrier,
            shipped_at: @order.shipped_at&.iso8601,
            delivered_at: @order.delivered_at&.iso8601,
            shipping_status: @order.shipping_status,
            tracking_info: @order.tracking_info,
            delivery_info: @order.delivery_info
          }

          # Add estimated_delivery_date if method exists
          if @order.respond_to?(:estimated_delivery_date) && @order.estimated_delivery_date
            order_data[:estimated_delivery_date] = @order.estimated_delivery_date.iso8601
          end

          render_success({ order: order_data }, 'Order tracking information retrieved successfully')
        end

        def apply_discount
          discount_code = params[:discount_code]
          return render_error('Discount code is required', :unprocessable_content) if discount_code.blank?

          result = @order.apply_discount(discount_code)

          if result[:success]
            render_success({
                             order: order_serializer(@order.reload),
                             discount: discount_serializer(result[:discount]),
                             discount_amount: result[:discount_amount]
                           }, 'Discount applied successfully')
          else
            render_error(result[:error], :unprocessable_content)
          end
        end

        def remove_discount
          result = @order.remove_discount

          if result[:success]
            render_success({
                             order: order_serializer(@order.reload)
                           }, 'Discount removed successfully')
          else
            render_error(result[:error], :unprocessable_content)
          end
        end

        private

        def ship_order_with_service
          ::Orders::ShippingService.ship_order(
            @order,
            current_user,
            tracking_number: params[:tracking_number],
            carrier: params[:carrier]
          )
        end

        def render_ship_response(result)
          if result[:success]
            render_success({ order: order_serializer(@order.reload) }, 'Order shipped successfully')
          else
            render_error(result[:error], :unprocessable_content, Array(result[:details]).presence)
          end
        end

        def deliver_order_with_service
          ::Orders::DeliveryService.deliver_order(
            @order,
            current_user,
            delivery_notes: params[:delivery_notes],
            delivery_signature: params[:delivery_signature]
          )
        end

        def render_deliver_response(result)
          if result[:success]
            render_success({ order: order_serializer(@order.reload) }, 'Order delivered successfully')
          else
            render_error(result[:error], :unprocessable_content, Array(result[:details]).presence)
          end
        end

        # Another customer's order answers 404, not 403, so its existence is not confirmed.
        def set_order
          @order = policy_scope(Order).find_by(id: params[:id])
          render_error('Order not found', :not_found) unless @order
        end

        # Contact details only. status moves through confirm/ship/deliver/cancel and payment_status
        # through payments (see reject_status_change).
        def order_params
          params.expect(order: %i[customer_name customer_email customer_phone])
        end

        # Setting a status directly skipped the transition rules, stock restoration and
        # notifications, so it is refused rather than silently ignored.
        def reject_status_change
          order = params[:order]
          return unless order.respond_to?(:key?) && (order.key?(:status) || order.key?(:payment_status))

          render_error('Order status cannot be set directly', :unprocessable_content,
                       ['Use the confirm, ship, deliver or cancel actions; payment_status follows the payments'])
        end

        def order_create_params
          params.expect(order: %i[user_id customer_name customer_email customer_phone])
        end

        def order_serializer(order)
          ::Orders::OrderSerializerService.serialize_order(order)
        end

        # With the code the customer used: not the discount's own when it was a coupon.
        def discount_serializer(discount)
          DiscountSerializer.new(discount).as_json.merge(code: @order.discount_code)
        end

        def order_item_serializer(item)
          ::Orders::OrderSerializerService.serialize_order_item(item)
        end
      end
    end
  end
end
