# frozen_string_literal: true

# Customers place and read their own orders; only admins change or move an order through its
# fulfilment steps.
class OrderPolicy < BasePolicy
  admin_actions :update, :destroy, :confirm, :cancel, :ship, :deliver

  class Scope < BasePolicy::Scope
    def resolve
      user&.admin? ? scope.all : scope.where(user_id: user&.id)
    end
  end
end
