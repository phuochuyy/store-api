# frozen_string_literal: true

module Checkout
  # Turns a cart into an order: items, stock, discount, shipping, tax and address in one transaction.
  # Any failure rolls back everything and leaves the cart as it was.
  class CheckoutService
    ITEM_KEYS = %i[product_id product_variant_id quantity].freeze
    ADDRESS_KEYS = %w[full_name phone address_line1 address_line2 city state postal_code country].freeze

    class Error < StandardError
      attr_reader :details

      def initialize(message, details = nil)
        super(message)
        @details = details
      end
    end

    class << self
      # @return [Hash] { success: true, order: } or { success: false, error:, details: }
      def call(user:, cart:, address:, shipping_method_id:, discount_code: nil)
        # The cart's lock makes a second checkout of the same cart wait, then find it completed.
        order = cart.with_lock do
          raise Error, 'Cart was already ordered' unless cart.active?

          lock_stock(cart)
          quote = quote!(cart: cart, address: address, shipping_method_id: shipping_method_id,
                         discount_code: discount_code)
          place_order!(user, cart, address, quote).tap do |placed|
            cart.completed!
            Orders::Events.publish('order_placed', placed)
          end
        end
        { success: true, order: order }
      rescue Error => e
        { success: false, error: e.message, details: e.details }
      end

      private

      # Keeps prices and stock still between the quote and the order. Always products then variants,
      # by id, so two checkouts of the same items cannot deadlock.
      def lock_stock(cart)
        items = CartItem.where(cart: cart)
        Product.where(id: items.select(:product_id)).order(:id).lock.pluck(:id)
        ProductVariant.where(id: items.select(:product_variant_id)).order(:id).lock.pluck(:id)
      end

      def quote!(**)
        result = QuoteService.call(**)
        raise Error.new(result[:error], result[:details]) unless result[:success]

        blocking = result[:warnings].select { |warning| warning[:blocking] }
        raise Error.new('Some items cannot be ordered', blocking.pluck(:message)) if blocking.any?

        result
      end

      def place_order!(user, cart, address, quote)
        result = Orders::OrderCreationService.create_order(
          order_params(user, cart, address), quote[:quote][:items].map { |item| item.slice(*ITEM_KEYS) }
        )
        raise Error.new(result[:error], Array(result[:details])) unless result[:success]

        result[:order].tap { |order| apply_amounts!(order, quote) }
      end

      def order_params(user, cart, address)
        {
          user_id: user.id, cart_id: cart.id,
          customer_name: user.name, customer_email: user.email, customer_phone: address.phone.presence || user.phone,
          shipping_address_snapshot: address.slice(*ADDRESS_KEYS)
        }
      end

      # After the items: the order's total is checked on every item, and must not go below zero.
      def apply_amounts!(order, quote)
        code = quote[:redeemable_code]
        raise Error, Discounts::RedeemableCode::LIMIT_REACHED if code && !code.claim!(order)

        order.update!(quote[:order_attributes])
        order.update_total_amount
      end
    end
  end
end
