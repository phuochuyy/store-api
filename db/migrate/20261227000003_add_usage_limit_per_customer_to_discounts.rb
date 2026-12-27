# How many orders of one customer may use a discount. Null, as for every existing discount: no such limit.
class AddUsageLimitPerCustomerToDiscounts < ActiveRecord::Migration[8.1]
  def change
    add_column :discounts, :usage_limit_per_customer, :integer
  end
end
