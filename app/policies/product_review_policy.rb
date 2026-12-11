# frozen_string_literal: true

# Only the author changes a review; the author or an admin deletes it.
class ProductReviewPolicy < BasePolicy
  def update?
    owner?
  end

  def destroy?
    owner? || admin?
  end

  def denial_message(action)
    action.to_s == 'update' ? 'You can only update your own reviews' : 'You can only delete your own reviews'
  end
end
