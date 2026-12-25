module Discounts
  class DiscountService
    extend Common::Pagination

    class << self
      def create_discount(params)
        discount = Discount.new(params)

        if discount.save
          { success: true, discount: discount }
        else
          { success: false, errors: discount.errors.full_messages }
        end
      end

      def update_discount(discount, params)
        if discount.update(params)
          { success: true, discount: discount }
        else
          { success: false, errors: discount.errors.full_messages }
        end
      end

      def delete_discount(discount)
        if discount.orders.exists?
          { success: false, error: 'Cannot delete discount with existing orders' }
        else
          discount.destroy
          { success: true }
        end
      end

      # List discounts with filters and pagination
      def list_discounts(filters: {}, pagination: {})
        discounts = Discount.all
        discounts = apply_filters(discounts, filters)
        discounts = paginate(discounts, **pagination)

        {
          discounts: discounts.map { |discount| DiscountSerializer.new(discount).as_json },
          pagination: pagination_meta(discounts)
        }
      end

      def validate_discount_code(code, order_amount = 0, order_items = [])
        discount = Discount.available.find_by(code: code.upcase)
        return { valid: false, error: 'Invalid discount code' } unless discount

        unless discount.meets_minimum_amount?(order_amount)
          return { valid: false, error: "Minimum order amount of $#{discount.minimum_amount} required" }
        end

        unless discount.applies_to_items?(order_items)
          return { valid: false, error: 'Discount does not apply to items in your order' }
        end

        return { valid: false, error: 'Discount usage limit reached' } unless discount.within_usage_limit?

        # A free-shipping code takes nothing off the items: the shipping fee is waived instead.
        discount_amount = discount.calculate_discount(order_amount).to_d
        if discount_amount <= 0 && discount.discount_type != 'free_shipping'
          return { valid: false, error: 'No discount applicable' }
        end

        {
          valid: true,
          discount: DiscountSerializer.new(discount).as_json,
          discount_amount: discount_amount,
          final_amount: order_amount - discount_amount
        }
      end

      # Single-use codes for the discount, all created or none. Nothing redeems them yet (KI-040).
      def generate_discount_codes(discount, quantity)
        codes = Coupon.transaction do
          Array.new(quantity) { discount.coupons.create!(code: generate_unique_coupon_code, discount_amount: 0).code }
        end
        { success: true, codes: codes }
      rescue ActiveRecord::RecordInvalid => e
        { success: false, error: e.message }
      end

      def get_discount_stats(discount)
        {
          total_usage: discount.used_count,
          remaining_usage: discount.usage_limit && (discount.usage_limit - discount.used_count),
          total_orders: discount.orders.count,
          total_discount_given: discount.orders.sum(:discount_amount),
          average_discount: discount.orders.average(:discount_amount),
          recent_usage: discount.orders.recent.limit(10).pluck(:created_at, :discount_amount)
                                .map { |ordered_at, amount| { ordered_at: ordered_at, discount_amount: amount } }
        }
      end

      private

      def apply_filters(discounts, filters)
        discounts = discounts.where(discount_type: filters[:discount_type]) if filters[:discount_type].present?
        discounts = discounts.where(is_active: filters[:is_active]) if filters[:is_active].present?
        if filters[:search].present?
          discounts = discounts.where(Search::Like.contains(Discount.arel_table[:name], filters[:search]))
        end
        if filters[:code].present?
          discounts = discounts.where(Search::Like.contains(Discount.arel_table[:code], filters[:code]))
        end

        discounts = discounts.where(created_at: (filters[:date_from])..) if filters[:date_from].present?

        discounts = discounts.where(created_at: ..(filters[:date_to])) if filters[:date_to].present?

        discounts
      end

      def generate_unique_coupon_code
        loop do
          code = "COUPON#{SecureRandom.hex(6).upcase}"
          break code unless Coupon.exists?(code: code)
        end
      end
    end
  end
end
