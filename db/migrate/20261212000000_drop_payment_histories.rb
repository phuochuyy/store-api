# frozen_string_literal: true

# payment_histories never had a model: nothing has written to it since it was created (KI-017).
# The order and payment history comes back as order_events in roadmap phase E5.
class DropPaymentHistories < ActiveRecord::Migration[8.1]
  def change
    drop_table :payment_histories do |t|
      t.references :payment, null: false, foreign_key: true, index: true
      t.string :action, null: false, index: true
      t.string :previous_status, index: true
      t.string :new_status, index: true
      t.decimal :amount, precision: 10, scale: 2
      t.string :transaction_id
      t.text :gateway_response
      t.string :performed_by, index: true
      t.datetime :performed_at, null: false, index: true
      t.text :notes
      t.json :metadata
      t.timestamps
      t.index %i[action performed_at]
      t.index %i[payment_id performed_at]
    end
  end
end
