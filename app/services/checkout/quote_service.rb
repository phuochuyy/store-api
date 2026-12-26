# frozen_string_literal: true

module Checkout
  # Prices a cart for a destination: subtotal, discount, shipping, tax and total. Writes nothing.
  #
  # Lines use today's prices, not the ones stored when they were added to the cart. Whatever the
  # customer should know before ordering (a changed price, a missing stock) is reported as a warning.
  class QuoteService
    CURRENCY = 'USD'

    # Quacks like an OrderItem for the shipping, tax and discount rules. id is the cart item's.
    Line = Data.define(:id, :product, :variant, :quantity, :cart_price) do
      delegate :stock_quantity, to: :sellable
      delegate :id, to: :product, prefix: true

      def sellable = variant || product
      def unit_price = sellable.price
      def total_price = unit_price * quantity
    end

    class << self
      # order_attributes are the same amounts as the columns of the order the checkout creates.
      # @return [Hash] { success: true, quote:, warnings:, can_checkout:, order_attributes:, redeemable_code: }
      #   or { success: false, error:, details: }
      def call(cart:, address:, shipping_method_id:, discount_code: nil)
        lines = build_lines(cart)
        return failure('Cart is empty') if lines.empty?

        destination = destination_for(address)
        errors = address_errors(address, destination)
        return failure('Shipping address is not valid', errors) if errors.any?

        price(lines, destination, shipping_method_id, discount_code, cart.user)
      end

      private

      def failure(error, details = nil)
        { success: false, error: error, details: details }
      end

      def build_lines(cart)
        cart.cart_items.includes(:product, :product_variant).order(:id).map do |item|
          Line.new(id: item.id, product: item.product, variant: item.product_variant,
                   quantity: item.quantity, cart_price: item.unit_price)
        end
      end

      def destination_for(address)
        { country_code: address.country.strip.upcase, region: address.state&.strip.presence }
      end

      def address_errors(address, destination)
        result = Address::AddressValidationService.validate(
          street: address.address_line1, city: address.city, state: destination[:region],
          postal_code: address.postal_code, country_code: destination[:country_code]
        )
        return [] if result[:valid]

        result[:errors] || [result[:error]]
      end

      def price(lines, destination, shipping_method_id, discount_code, user)
        subtotal = lines.sum(&:total_price)

        shipping = Shipping::ShippingCostCalculatorService.calculate(
          lines, shipping_method_id: shipping_method_id, **destination
        )
        return failure(shipping[:error]) unless shipping[:success]

        discount = discount_for(discount_code, user, subtotal, lines, shipping[:shipping_cost])
        return failure(discount[:error]) if discount[:error]

        tax = tax_for(lines, destination)
        return failure(tax[:error]) unless tax[:success]

        build_result(lines, subtotal, shipping, discount, tax)
      end

      def build_result(lines, subtotal, shipping, discount, tax)
        warnings = warnings_for(lines)
        {
          success: true,
          quote: build_quote(lines, subtotal, shipping, discount, tax),
          warnings: warnings,
          can_checkout: warnings.none? { |warning| warning[:blocking] },
          order_attributes: order_attributes(shipping, discount, tax),
          redeemable_code: discount[:redeemable]
        }
      end

      # A free-shipping code is worth the shipping cost. Taking it as a discount, instead of quoting
      # no shipping, is what lets Order#remove_discount put the cost back.
      # @return [Hash] { redeemable:, amount: } or { error: }
      def discount_for(code, user, subtotal, lines, shipping_cost)
        return { redeemable: nil, amount: 0 } if code.blank?

        redeemable = Discounts::RedeemableCode.find(code, user: user)
        return { error: Discounts::RedeemableCode::INVALID } unless redeemable

        refusal = redeemable.refusal(subtotal, lines)
        return { error: refusal } if refusal

        amount = redeemable.free_shipping? ? shipping_cost : redeemable.discount.amount_off(subtotal)
        amount.positive? ? { redeemable: redeemable, amount: amount } : { error: 'No discount applicable' }
      end

      # The shop collects no tax where it has no rate; any other failure must not pass as "no tax".
      def tax_for(lines, destination)
        result = Tax::TaxCalculatorService.calculate(lines, **destination)
        result[:reason] == :no_rate ? { success: true, tax_amount: 0 } : result
      end

      def build_quote(lines, subtotal, shipping, discount, tax)
        shipping_cost = shipping[:shipping_cost].to_d
        discount_amount = discount[:amount].to_d
        tax_amount = tax[:tax_amount].to_d

        {
          currency: CURRENCY,
          items: lines.map { |line| serialize_line(line) },
          subtotal: subtotal,
          discount_code: discount[:redeemable]&.code,
          discount_amount: discount_amount,
          shipping_method: shipping[:shipping_method].slice(:id, :name, :estimated_days),
          free_shipping: discount[:redeemable]&.free_shipping? || shipping[:free_shipping],
          shipping_cost: shipping_cost,
          tax_amount: tax_amount,
          total: subtotal - discount_amount + shipping_cost + tax_amount
        }
      end

      def order_attributes(shipping, discount, tax)
        {
          currency: CURRENCY,
          shipping_method_id: shipping[:shipping_method].id,
          shipping_cost: shipping[:shipping_cost],
          shipping_weight: shipping[:weight],
          discount_id: discount[:redeemable]&.discount&.id,
          discount_code: discount[:redeemable]&.code,
          discount_amount: discount[:amount],
          tax_rate_id: tax[:tax_rate]&.id,
          tax_rate_value: tax[:tax_rate_value],
          tax_amount: tax[:tax_amount]
        }
      end

      def serialize_line(line)
        {
          cart_item_id: line.id,
          product_id: line.product_id,
          product_variant_id: line.variant&.id,
          product_name: line.product.name,
          variant_name: line.variant&.name,
          quantity: line.quantity,
          unit_price: line.unit_price,
          total_price: line.total_price
        }
      end

      def warnings_for(lines)
        plain = lines.reject(&:variant).map(&:product_id)
        need_variant = ProductVariant.active.where(product_id: plain).distinct.pluck(:product_id)

        lines.flat_map do |line|
          [price_warning(line), availability_warning(line, need_variant.include?(line.product_id))].compact
        end
      end

      def price_warning(line)
        return if line.unit_price == line.cart_price

        message = "The price changed from #{line.cart_price} to #{line.unit_price}"
        warning(line, 'price_changed', message, blocking: false)
      end

      def availability_warning(line, product_has_variants)
        if !line.product.active?
          warning(line, 'product_unavailable', 'This product is no longer available')
        elsif line.variant && !line.variant.is_active
          warning(line, 'variant_unavailable', 'This variant is no longer available')
        elsif line.variant.nil? && product_has_variants
          warning(line, 'variant_required', 'Select a variant for this product')
        elsif line.stock_quantity < line.quantity
          warning(line, 'insufficient_stock', "Only #{line.stock_quantity} items available in stock")
        end
      end

      # A blocking warning means the order cannot be placed until the customer fixes the line.
      def warning(line, code, message, blocking: true)
        { cart_item_id: line.id, code: code, message: message, blocking: blocking }
      end
    end
  end
end
