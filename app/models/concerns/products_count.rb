# frozen_string_literal: true

# products_count for brands and categories: the products customers can see. Lists load it with
# `with_products_count`, one subquery in the same SELECT, instead of a COUNT query per record.
module ProductsCount
  extend ActiveSupport::Concern

  included do
    scope :with_products_count, lambda {
      select(arel_table[Arel.star],
             "(SELECT COUNT(*) FROM products WHERE products.#{model_name.singular}_id = #{table_name}.id " \
             "AND products.status = 'active') " \
             'AS products_count')
    }
  end

  def products_count
    has_attribute?(:products_count) ? self[:products_count] : products.active.count
  end
end
