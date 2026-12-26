# frozen_string_literal: true

# Everybody sees approved reviews of products on sale; customers also their own; admins see and moderate every
# review. Only the author changes a review; the author or an admin deletes it.
class ProductReviewPolicy < BasePolicy
  admin_actions :moderate

  def update?
    owner?
  end

  def destroy?
    owner? || admin?
  end

  def denial_message(action)
    case action.to_s
    when 'update' then 'You can only update your own reviews'
    when 'destroy' then 'You can only delete your own reviews'
    else super
    end
  end

  class Scope < BasePolicy::Scope
    def resolve
      return scope.all if user&.admin?

      approved = scope.where(status: 'approved', product: Product.active)
      user ? approved.or(scope.where(user: user)) : approved
    end
  end
end
