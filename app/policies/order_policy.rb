# frozen_string_literal: true

# Customers read their own orders and place them through the checkout (CheckoutController). Only
# admins create an order by hand, change it or move it through its fulfilment steps.
class OrderPolicy < BasePolicy
  admin_actions :create, :update, :destroy, :confirm, :cancel, :ship, :deliver

  class Scope < BasePolicy::Scope
    def resolve
      user&.admin? ? scope.all : scope.where(user_id: user&.id)
    end
  end
end
