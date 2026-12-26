# frozen_string_literal: true

module Discounts
  # What a customer types as a discount code: a discount's own code, or a single-use coupon of one.
  #
  # Answer +code+ to customers, never discount.code: for a coupon, that is the discount's own code,
  # which can be used many times.
  class RedeemableCode
    INVALID = 'Invalid discount code'
    LIMIT_REACHED = 'Discount usage limit reached'

    attr_reader :discount, :coupon

    # @param user [User, nil] A coupon issued to a user works for that user only
    # @param order [Order, nil] Also finds the coupon this order already holds
    # @return [RedeemableCode, nil]
    def self.find(code, user:, order: nil)
      code = code.to_s.strip.upcase
      discount = Discount.available.find_by(code: code)
      return new(discount) if discount

      coupons = order ? Coupon.available.or(Coupon.used.where(order: order)) : Coupon.available
      coupon = coupons.usable_by(user).joins(:discount).merge(Discount.available).find_by(code: code)
      new(coupon.discount, coupon) if coupon
    end

    def initialize(discount, coupon = nil)
      @discount = discount
      @coupon = coupon
    end

    def code
      (coupon || discount).code
    end

    def free_shipping?
      discount.discount_type == 'free_shipping'
    end

    # Why the code cannot be used for these items, or nil.
    def refusal(amount, items)
      minimum = discount.minimum_amount
      return "Minimum order amount of $#{minimum} required" unless discount.meets_minimum_amount?(amount)
      return 'Discount does not apply to items in your order' unless discount.applies_to_items?(items)

      LIMIT_REACHED unless discount.within_usage_limit?
    end

    # Takes one use of the discount, and the coupon if there is one. When it returns false one of the
    # two may already be taken, so the caller must roll back its transaction.
    def claim!(order)
      discount.claim_usage! && (coupon.nil? || coupon.redeem!(order))
    end
  end
end
