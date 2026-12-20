# frozen_string_literal: true

# Customers pay for and read the payments of their own orders; listing, changing, refunding and
# confirming payments is for admins.
class PaymentPolicy < BasePolicy
  admin_actions :index, :update, :destroy, :refund, :confirm, :record_manual_refund

  class Scope < BasePolicy::Scope
    def resolve
      user&.admin? ? scope.all : scope.joins(:order).where(orders: { user_id: user&.id })
    end
  end
end
