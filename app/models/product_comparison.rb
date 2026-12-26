# The products a user compares, in order, are its items. The product_ids text column (NOT NULL)
# holds an older JSON copy of the same list and is kept in step. The `products` association owns
# the product_ids / product_ids= methods, so the column is read and written as self[:product_ids].
class ProductComparison < ApplicationRecord
  belongs_to :user
  has_many :product_comparison_items, dependent: :destroy
  has_many :products, through: :product_comparison_items

  validate :products_chosen

  # Preloads what ordered_products and the comparison serializer read.
  scope :with_products, -> { includes(product_comparison_items: { product: Product::LISTING_INCLUDES }) }

  # Product ids in comparison order. Comparisons saved before the items existed fall back to the
  # JSON column.
  def product_ids_array
    items = ordered_items
    return items.map(&:product_id) if items.any?

    legacy_product_ids
  end

  # The compared products that are still on sale, in order.
  def ordered_products
    items = ordered_items
    return items.map(&:product).select(&:active?) if items.any?

    ids = legacy_product_ids
    Product.active.with_listing_associations.where(id: ids).index_by(&:id).values_at(*ids).compact
  end

  # Replaces the compared products. On a saved comparison the old items are deleted at once, so
  # call it in a transaction with the save.
  def product_ids_array=(ids)
    ids = Array(ids).map(&:to_i).reject(&:zero?)
    self[:product_ids] = ids.to_json
    product_comparison_items.destroy_all if persisted?
    ids.each_with_index do |product_id, position|
      product_comparison_items.build(product_id: product_id, position: position)
    end
  end

  private

  def ordered_items
    product_comparison_items.sort_by { |item| [item.position, item.created_at || Time.current] }
  end

  def legacy_product_ids
    raw = self[:product_ids]
    return [] if raw.blank?

    JSON.parse(raw)
  rescue JSON::ParserError
    raw.split(',').map(&:strip).map(&:to_i)
  end

  def products_chosen
    errors.add(:base, 'Choose the products to compare') if product_ids_array.empty?
  end
end
