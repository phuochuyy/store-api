# frozen_string_literal: true

# Discount codes are secrets handed out to customers, so only admins list or read them. A
# customer checks a code they were given with validate, and applies it to an order.
class DiscountPolicy < BasePolicy
  admin_actions :index, :show, :create, :update, :destroy, :stats, :generate_codes

  def validate?
    authenticated?
  end
end
