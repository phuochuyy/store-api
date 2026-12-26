# frozen_string_literal: true

module Products
  # Which variant of a product is being bought, in a cart or in an order. A product with active
  # variants must be bought as one of them: each has its own price and stock.
  class VariantSelectionService
    # @return [Array(ProductVariant | nil, String | nil)] The variant and an error; both nil for a
    #   product sold without variants
    def self.resolve(product, product_variant_id)
      if product_variant_id.blank?
        return [nil, 'Select a variant for this product'] if product.product_variants.active.exists?

        return [nil, nil]
      end

      variant = product.product_variants.find_by(id: product_variant_id)
      return [nil, 'Variant not found'] unless variant
      return [nil, 'Variant is not available'] unless variant.is_active

      [variant, nil]
    end
  end
end
