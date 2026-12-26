# frozen_string_literal: true

# products_count for brands and categories: the products customers can see. Lists load it with
# `with_products_count`, one subquery in the same SELECT, instead of a COUNT query per record.
module ProductsCount
  extend ActiveSupport::Concern

  included do
    scope :with_products_count, lambda {
      select(arel_table[Arel.star],
             "(SELECT COUNT(*) FROM products WHERE #{counted_products} AND products.status = 'active') " \
             'AS products_count')
    }
  end

  class_methods do
    def counted_products
      "products.#{model_name.singular}_id = #{table_name}.id"
    end
  end

  def products_count
    has_attribute?(:products_count) ? self[:products_count] : active_products.count
  end

  def active_products
    products.active
  end
end
