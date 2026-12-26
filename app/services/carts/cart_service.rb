module Carts
  class CartService
    class << self
      def get_or_create_cart(user: nil, session_id: nil)
        if user.present?
          cart = Cart.find_or_create_for_user(user)
        elsif session_id.present?
          cart = Cart.find_or_create_for_session(session_id)
        else
          raise ArgumentError, 'Either user or session_id must be provided'
        end

        {
          success: true,
          cart: cart,
          cart_items: cart.cart_items
        }
      end

      # A product with active variants must be added as one of them; each variant has its own price and stock.
      def add_to_cart(cart, product_id, quantity = 1, product_variant_id: nil)
        quantity = Integer(quantity, exception: false)
        return failure('Quantity must be a positive whole number') unless quantity&.positive?

        product = Product.find(product_id)
        variant, error = resolve_variant(product, product_variant_id)
        return failure(error) if error

        in_cart = cart.item_for(product, variant)&.quantity.to_i
        error = stock_error(variant || product, in_cart + quantity)
        return failure(error) if error

        cart.add_product(product, quantity, variant: variant)

        {
          success: true,
          cart: cart.reload,
          cart_items: cart.cart_items,
          message: 'Product added to cart successfully'
        }
      rescue ActiveRecord::RecordNotFound
        failure('Product not found')
      end

      def remove_from_cart(cart, cart_item)
        cart_item.destroy!

        {
          success: true,
          cart: cart.reload,
          cart_items: cart.cart_items,
          message: 'Product removed from cart successfully'
        }
      end

      # Zero removes the line. The stock checked is the line's variant's, or the product's without one.
      def update_cart_item_quantity(cart, cart_item, quantity)
        quantity = Integer(quantity, exception: false)
        return failure('Quantity must be a whole number') if quantity.nil?
        return remove_from_cart(cart, cart_item).merge(message: 'Cart updated successfully') unless quantity.positive?

        error = stock_error(cart_item.product_variant || cart_item.product, quantity)
        return failure(error) if error

        cart_item.update!(quantity: quantity)

        {
          success: true,
          cart: cart.reload,
          cart_items: cart.cart_items,
          message: 'Cart updated successfully'
        }
      end

      def clear_cart(cart)
        cart.clear

        {
          success: true,
          cart: cart.reload,
          cart_items: [],
          message: 'Cart cleared successfully'
        }
      end

      def get_cart_details(cart)
        {
          success: true,
          cart: cart,
          cart_items: cart.cart_items,
          total_items: cart.total_items,
          total_amount: cart.total_amount
        }
      end

      def merge_carts(guest_cart, user_cart)
        if guest_cart.empty?
          return { success: true, cart: user_cart, cart_items: user_cart.cart_items,
                   message: 'Carts merged successfully' }
        end

        guest_cart.cart_items.includes(:product, :product_variant).each do |guest_item|
          existing_item = user_cart.cart_items.find_by(
            product_id: guest_item.product_id,
            product_variant_id: guest_item.product_variant_id
          )

          if existing_item
            new_quantity = existing_item.quantity + guest_item.quantity
            max_qty = (guest_item.product_variant || guest_item.product).stock_quantity
            new_quantity = max_qty if max_qty.present? && new_quantity > max_qty
            existing_item.update!(quantity: new_quantity)
          else
            user_cart.add_product(guest_item.product, guest_item.quantity, variant: guest_item.product_variant)
          end
        end

        guest_cart.update!(status: 'abandoned')
        user_cart.calculate_total_amount

        {
          success: true,
          cart: user_cart.reload,
          cart_items: user_cart.cart_items,
          message: 'Carts merged successfully'
        }
      end

      private

      def failure(error)
        { success: false, error: error }
      end

      # Returns [variant, error]. The variant must belong to the product and be active.
      def resolve_variant(product, product_variant_id)
        if product_variant_id.blank?
          return [nil, 'Select a variant for this product'] if product.product_variants.active.exists?

          return [nil, nil]
        end

        variant = product.product_variants.find_by(id: product_variant_id)
        return [nil, 'Variant not found'] unless variant
        return [nil, 'Variant is not available'] unless variant.is_active

        [variant, nil]
      end

      # stock_item is a ProductVariant or a Product; requested is the quantity the line would hold.
      def stock_error(stock_item, requested)
        return 'Product is out of stock' unless stock_item.in_stock?
        return if requested <= stock_item.stock_quantity

        "Only #{stock_item.stock_quantity} items available in stock"
      end
    end
  end
end
