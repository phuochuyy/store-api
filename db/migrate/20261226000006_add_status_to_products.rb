# draft: being prepared; active: on sale; archived: no longer sold. The products there are stay on sale.
class AddStatusToProducts < ActiveRecord::Migration[8.1]
  def change
    add_column :products, :status, :string, null: false, default: 'active'
    add_index :products, :status
  end
end
