# For Search::Suggestions, and for the name filter of the product list. pg_trgm comes with PostgreSQL, and the
# owner of a database may enable it.
class AddTrigramIndexToProductNames < ActiveRecord::Migration[8.1]
  def change
    enable_extension 'pg_trgm'
    add_index :products, :name, using: :gin, opclass: :gin_trgm_ops, name: 'index_products_on_name_trigram'
  end
end
