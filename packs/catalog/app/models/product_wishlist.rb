class ProductWishlist < ApplicationRecord
  belongs_to :user
  belongs_to :product

  # A product that is taken off sale leaves the wishlist, and comes back with it.
  scope :on_sale, -> { joins(:product).merge(Product.active) }

  validates :user_id, uniqueness: { scope: :product_id }
end
