# When the customer was reminded of the cart they left. Each cart gets one reminder.
class AddRemindedAtToCarts < ActiveRecord::Migration[8.1]
  def change
    add_column :carts, :reminded_at, :datetime
  end
end
