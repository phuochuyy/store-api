class ProductReview < ApplicationRecord
  STATUSES = %w[pending approved rejected].freeze

  belongs_to :user
  belongs_to :product
  has_many :votes, class_name: 'ProductReviewVote', dependent: :delete_all

  validates :rating, presence: true, inclusion: { in: 1..5 }
  validates :user_id, uniqueness: { scope: :product_id }
  validates :status, inclusion: { in: STATUSES }

  scope :approved, -> { where(status: 'approved') }
  scope :recent, -> { order(created_at: :desc) }
  scope :verified_purchases, -> { where(verified_purchase: true) }
  scope :most_helpful, -> { order(helpful_count: :desc) }

  # A review is a verified purchase when its author received the product in a delivered order.
  before_create :mark_verified_purchase

  private

  def mark_verified_purchase
    self.verified_purchase = user.orders.delivered.joins(:order_items)
                                 .exists?(order_items: { product_id: product_id })
  end
end
