# frozen_string_literal: true

module Api
  module V1
    class CheckoutController < Api::V1::BaseController
      # POST /api/v1/checkout/preview
      # Prices the cart without placing an order.
      def preview
        cart_id, address_id, shipping_method_id =
          params.expect(:cart_id, :shipping_address_id, :shipping_method_id)

        result = ::Checkout::QuoteService.call(
          cart: current_user.carts.active.find(cart_id),
          address: current_user.user_addresses.find(address_id),
          shipping_method_id: shipping_method_id,
          discount_code: params.permit(:discount_code)[:discount_code]
        )

        if result[:success]
          render_success(result.slice(:quote, :warnings, :can_checkout), 'Checkout preview calculated successfully')
        else
          render_error(result[:error], :unprocessable_content, result[:details])
        end
      end
    end
  end
end
