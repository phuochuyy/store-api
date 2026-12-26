# A cart holds one line per product and variant, so two sizes of one shirt can sit side by side.
# NULLS NOT DISTINCT (PostgreSQL 15+) keeps a single line for a product bought without a variant.
# The old (cart_id, product_id) index was stricter, so existing rows already satisfy the new one.
class AddVariantToCartItemsUniqueIndex < ActiveRecord::Migration[8.1]
  def change
    remove_index :cart_items, %i[cart_id product_id], unique: true,
                                                      name: 'index_cart_items_on_cart_id_and_product_id'
    add_index :cart_items, %i[cart_id product_id product_variant_id], unique: true, nulls_not_distinct: true,
                                                                      name: 'index_cart_items_on_cart_product_variant'
  end
end
