# Every refund of a payment. Until now a refund was only the payment's status and one amount in its
# metadata, so a payment could be refunded once and the rest of its money was out of reach.
class CreateRefunds < ActiveRecord::Migration[8.1]
  def up
    create_table :refunds do |t|
      t.references :payment, null: false, foreign_key: true, index: false
      t.references :requested_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.decimal :amount, precision: 10, scale: 2, null: false
      t.string :status, null: false, default: 'pending'
      t.string :reason
      t.string :idempotency_key, null: false
      t.string :gateway_refund_id
      t.string :failure_reason
      t.datetime :processed_at
      t.timestamps
    end
    # Also the index for reading a payment's refunds.
    add_index :refunds, %i[payment_id idempotency_key], unique: true
    add_check_constraint :refunds, 'amount > 0', name: 'refunds_amount_positive'

    copy_refunds_from_payments
  end

  def down
    drop_table :refunds
  end

  private

  # A partial refund without a recorded amount is left out: how much went back is not known.
  def copy_refunds_from_payments
    execute <<~SQL.squish
      INSERT INTO refunds (payment_id, amount, status, reason, idempotency_key, processed_at, created_at, updated_at)
      SELECT id, refunded, 'succeeded', reason, 'before-refunds-table', updated_at, updated_at, updated_at
      FROM (
        SELECT id, updated_at, metadata->>'refund_reason' AS reason,
               CASE WHEN status = 'refunded' THEN amount
                    WHEN metadata->>'refund_amount' ~ '^[0-9]+([.][0-9]+)?$'
                      THEN LEAST(ROUND((metadata->>'refund_amount')::numeric, 2), amount)
               END AS refunded
        FROM payments
        WHERE status IN ('refunded', 'partially_refunded')
      ) AS earlier
      WHERE refunded > 0
    SQL
  end
end
