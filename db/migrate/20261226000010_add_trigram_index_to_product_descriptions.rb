# With the index on the name, lets the product search find its rows without reading every description.
class AddTrigramIndexToProductDescriptions < ActiveRecord::Migration[8.1]
  def change
    add_index :products, :description, using: :gin, opclass: :gin_trgm_ops,
                                       name: 'index_products_on_description_trigram'
  end
end
