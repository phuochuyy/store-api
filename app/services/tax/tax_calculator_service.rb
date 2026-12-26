# frozen_string_literal: true

module Tax
  class TaxCalculatorService
    class << self
      # Calculate tax for an order
      # @param order_items [Array<OrderItem>] Order items to calculate tax for
      # @param country_code [String] Destination country code
      # @param region [String] Optional region/state
      # @return [Hash] Result with tax amount and details
      def calculate(order_items, country_code:, region: nil)
        return { success: false, error: 'Order items are required' } if order_items.blank?
        return { success: false, error: 'Country code is required' } if country_code.blank?

        rates = location_rates(country_code, region)
        paths = Hash.new { |known, id| known[id] = Category.path_ids(id) }
        rated_items = order_items.filter_map do |item|
          rate = rate_for(item, rates, paths)
          [item, rate] if rate
        end
        return no_rate_response if rated_items.empty?

        # An item without a rate of its own is not taxed.
        breakdown = rated_items.map { |item, rate| calculate_item_tax(item, rate) }

        # The order records one rate: a category's own rate before the general one.
        primary_tax_rate = rated_items.map(&:last).min_by { |rate| rate.category_id ? 0 : 1 }

        {
          success: true,
          tax_amount: breakdown.sum { |line| line[:tax_amount] }.round(2),
          tax_rate: primary_tax_rate,
          tax_rate_value: primary_tax_rate.tax_rate,
          tax_breakdown: breakdown.select { |line| line[:tax_amount].positive? }
        }
      rescue StandardError => e
        Rails.logger.error "Tax calculation error: #{e.message}"
        Rails.logger.error e.backtrace.join("\n")
        { success: false, error: 'Failed to calculate tax', details: e.message }
      end

      private

      # reason lets a caller tell "no tax here" from a failure.
      def no_rate_response
        { success: false, reason: :no_rate, error: 'No tax rate found for this location' }
      end

      # The rates of the region plus the country-wide ones (no region). Another region's rates never apply.
      def location_rates(country_code, region)
        TaxRate.active.for_country(country_code).where(region: [region.presence, nil].uniq).order(:id).to_a
      end

      # Most specific first: the item's category, then those above it, nearest first, then the region, then the
      # country-wide general rate.
      def rate_for(item, rates, paths)
        path = rates.any?(&:category_id) ? paths[item.product.category_id].reverse : []
        rates.select { |rate| rate.category_id.nil? || path.include?(rate.category_id) }
             .max_by { |rate| [path.index(rate.category_id) || -1, rate.region ? 1 : 0] }
      end

      def calculate_item_tax(item, tax_rate)
        product = item.product
        item_subtotal = item.unit_price * item.quantity
        tax_amount = tax_rate.calculate_tax(item_subtotal)

        {
          order_item_id: item.id,
          product_id: product.id,
          tax_rate_id: tax_rate.id,
          tax_rate_value: tax_rate.tax_rate,
          tax_amount: tax_amount,
          subtotal: item_subtotal
        }
      end
    end
  end
end
