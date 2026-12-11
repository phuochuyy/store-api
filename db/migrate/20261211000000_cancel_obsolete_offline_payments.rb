class CancelObsoleteOfflinePayments < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      UPDATE payments
      SET status = 'cancelled', failure_reason = 'Order already paid or cancelled',
          processed_at = CURRENT_TIMESTAMP, updated_at = CURRENT_TIMESTAMP
      FROM orders, payment_methods
      WHERE payments.order_id = orders.id AND payments.payment_method_id = payment_methods.id
        AND payments.status = 'pending'
        AND payment_methods.gateway_type IN ('cash_on_delivery', 'bank_transfer')
        AND (orders.status = 'cancelled' OR orders.payment_status IN ('paid', 'refunded', 'partially_refunded'))
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration, 'Reopening obsolete payments would permit duplicate collection'
  end
end
