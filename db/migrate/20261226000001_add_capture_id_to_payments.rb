# PayPal names a payment twice: the order the customer approves (transaction_id) and the capture that takes
# the money. Refunds and disputes refer to the capture.
class AddCaptureIdToPayments < ActiveRecord::Migration[8.1]
  def change
    add_column :payments, :capture_id, :string
    add_index :payments, :capture_id, unique: true
  end
end
