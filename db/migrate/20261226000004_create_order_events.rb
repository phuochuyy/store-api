# The history of an order: every change of its status, payments, refunds and returns, and the notes of admins.
# Orders placed before this migration have no earlier history.
class CreateOrderEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :order_events do |t|
      t.references :order, null: false, foreign_key: true
      t.references :actor, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :event, null: false
      t.string :from_state
      t.string :to_state
      t.jsonb :details, null: false, default: {}
      t.datetime :created_at, null: false
    end
  end
end
