# frozen_string_literal: true

module Api
  module V1
    module Carts
      class ItemsController < Api::V1::BaseController
        before_action :set_cart
        before_action :reject_ordered_cart, only: %i[create update destroy]
        before_action :set_cart_item, only: %i[show update destroy]

        def index
          cart_items = @cart.cart_items

          render_success({
                           cart_items: cart_items,
                           total_items: @cart.total_items,
                           total_amount: @cart.total_amount
                         }, 'Cart items retrieved successfully')
        end

        def show
          render_success({
                           cart_item: @cart_item,
                           product: @cart_item.product
                         }, 'Cart item retrieved successfully')
        end

        def create
          result = ::Carts::CartService.add_to_cart(
            @cart,
            cart_item_params[:product_id],
            cart_item_params[:quantity] || 1,
            product_variant_id: cart_item_params[:product_variant_id]
          )

          if result[:success]
            render_success({
                             cart: result[:cart],
                             cart_items: result[:cart_items]
                           }, result[:message], :created)
          else
            render_error(result[:error], :unprocessable_content)
          end
        end

        def update
          result = ::Carts::CartService.update_cart_item_quantity(
            @cart,
            @cart_item,
            cart_item_params[:quantity]
          )

          if result[:success]
            render_success({
                             cart: result[:cart],
                             cart_items: result[:cart_items]
                           }, result[:message])
          else
            render_error(result[:error], :unprocessable_content)
          end
        end

        def destroy
          result = ::Carts::CartService.remove_from_cart(@cart, @cart_item)

          render_success({
                           cart: result[:cart],
                           cart_items: result[:cart_items]
                         }, result[:message])
        end

        private

        def set_cart
          @cart = if current_user
                    current_user.carts.find(params[:cart_id])
                  else
                    Cart.find_by(id: params[:cart_id], session_id: session_id)
                  end

          render_error('Cart not found', :not_found) unless @cart
        end

        def reject_ordered_cart
          render_error('Cart was already ordered', :unprocessable_content) if @cart.completed?
        end

        def set_cart_item
          @cart_item = @cart.cart_items.find(params[:id])
        rescue ActiveRecord::RecordNotFound
          render_error('Cart item not found', :not_found)
        end

        def cart_item_params
          params.expect(cart_item: %i[product_id product_variant_id quantity])
        end

        def session_id
          request.headers['X-Session-ID'] || session.id
        end
      end
    end
  end
end
