# What the checkout (phase E2) records on an order: its currency, the cart it came from, and the
# address as it was when the order was placed. The unique cart_id lets a cart become one order only.
class AddCheckoutColumnsToOrders < ActiveRecord::Migration[8.1]
  def change
    add_column :orders, :currency, :string, limit: 3, null: false, default: 'USD'
    add_column :orders, :shipping_address_snapshot, :jsonb
    add_reference :orders, :cart, foreign_key: { on_delete: :nullify }, index: { unique: true }
  end
end
