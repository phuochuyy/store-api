# == Schema Information
#
# Table name: cart_items
#
#  id         :integer          not null, primary key
#  cart_id    :integer          not null
#  product_id :integer          not null
#  product_variant_id :integer
#  quantity   :integer          not null, default(1)
#  unit_price :decimal(10, 2)   not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#

class CartItem < ApplicationRecord
  belongs_to :cart
  belongs_to :product
  belongs_to :product_variant, optional: true

  validates :quantity, presence: true, numericality: { only_integer: true, greater_than: 0 }
  validates :unit_price, presence: true, numericality: { greater_than: 0 }
  # Uniqueness should include variant if present
  validates :product_id, uniqueness: {
    scope: %i[cart_id product_variant_id],
    message: 'Product with same variant already in cart'
  }
  validate :variant_belongs_to_product, if: -> { product_variant.present? }

  scope :for_sale, lambda {
    lines = joins(:product).merge(Product.active).left_joins(:product_variant)
    lines.where(product_variant_id: nil, products: { stock_quantity: 1.. })
         .or(lines.where(product_variants: { is_active: true, stock_quantity: 1.. }))
  }

  before_validation :set_unit_price_from_variant_or_product, if: -> { unit_price.nil? }
  after_create :update_cart_total
  after_update :update_cart_total
  after_destroy :update_cart_total

  def total_price
    quantity * unit_price
  end

  def increment_quantity(amount = 1)
    self.quantity += amount
    save!
  end

  def decrement_quantity(amount = 1)
    self.quantity -= amount
    if quantity <= 0
      destroy
    else
      save!
    end
  end

  def variant_display_name
    return product.name unless product_variant

    product_variant.variant_display_name
  end

  private

  def set_unit_price_from_variant_or_product
    if product_variant.present?
      self.unit_price = product_variant.price
    elsif product.present?
      self.unit_price = product.price
    end
  end

  def variant_belongs_to_product
    return unless product_variant && product

    return if product_variant.product_id == product.id

    errors.add(:product_variant, 'must belong to the selected product')
  end

  def update_cart_total
    cart.calculate_total_amount
  end
end
