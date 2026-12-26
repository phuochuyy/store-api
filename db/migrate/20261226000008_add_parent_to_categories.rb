# Categories form a tree. The ones there are stay at the top.
class AddParentToCategories < ActiveRecord::Migration[8.1]
  def change
    add_reference :categories, :parent, foreign_key: { to_table: :categories }
  end
end
