# frozen_string_literal: true

# A user marking a review as helpful. One per user and review (a unique index backs it up); the
# review counts them in helpful_count.
class ProductReviewVote < ApplicationRecord
  belongs_to :product_review, counter_cache: :helpful_count
  belongs_to :user

  validate :one_vote_per_user, on: :create
  validate :not_own_review

  private

  def one_vote_per_user
    return unless ProductReviewVote.exists?(product_review_id: product_review_id, user_id: user_id)

    errors.add(:base, 'You already marked this review as helpful')
  end

  def not_own_review
    errors.add(:base, 'You cannot vote on your own review') if product_review && product_review.user_id == user_id
  end
end
