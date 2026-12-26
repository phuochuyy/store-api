# frozen_string_literal: true

module Api
  module V1
    class CheckoutController < Api::V1::BaseController
      include Api::Idempotency

      around_action :run_once_per_idempotency_key, only: %i[create]

      # POST /api/v1/checkout
      # Places an order from the cart.
      def create
        result = ::Checkout::CheckoutService.call(user: current_user, **checkout_params)
        return render_failure(result) unless result[:success]

        order = result[:order]
        render_success({
                         order: ::Orders::OrderSerializerService.serialize_order(order),
                         order_items: order.order_items.map do |item|
                           ::Orders::OrderSerializerService.serialize_order_item(item)
                         end
                       }, 'Order placed successfully', :created)
      end

      # POST /api/v1/checkout/preview
      # Prices the cart without placing an order.
      def preview
        result = ::Checkout::QuoteService.call(**checkout_params)
        return render_failure(result) unless result[:success]

        render_success(result.slice(:quote, :warnings, :can_checkout), 'Checkout preview calculated successfully')
      end

      private

      # Another customer's cart or address, or a cart already ordered, answers 404.
      def checkout_params
        cart_id, address_id, shipping_method_id =
          params.expect(:cart_id, :shipping_address_id, :shipping_method_id)

        {
          cart: current_user.carts.active.find(cart_id),
          address: current_user.user_addresses.find(address_id),
          shipping_method_id: shipping_method_id,
          discount_code: params.permit(:discount_code)[:discount_code]
        }
      end

      def render_failure(result)
        render_error(result[:error], :unprocessable_content, result[:details])
      end
    end
  end
end
