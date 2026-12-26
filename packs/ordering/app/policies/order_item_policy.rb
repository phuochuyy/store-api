# frozen_string_literal: true

# The order's owner reads its items; only admins add, change or remove them.
class OrderItemPolicy < BasePolicy
  admin_actions :create, :update, :destroy

  class Scope < BasePolicy::Scope
    def resolve
      user&.admin? ? scope.all : scope.joins(:order).where(orders: { user_id: user&.id })
    end
  end
end
