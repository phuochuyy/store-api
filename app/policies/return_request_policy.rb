# frozen_string_literal: true

# Customers read and cancel their own return requests; approving, rejecting and completing
# one is for admins.
class ReturnRequestPolicy < BasePolicy
  admin_actions :update

  class Scope < BasePolicy::Scope
    def resolve
      user&.admin? ? scope.all : scope.where(user_id: user&.id)
    end
  end
end
