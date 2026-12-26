# The wallet gateway was only ever simulated and is gone. Its payment methods can no longer be used, but past
# payments keep them. No money can be sent back through a gateway, so they become an offline type: refunds
# on them are made by hand.
class RetireWalletPaymentMethods < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL.squish
      UPDATE payment_methods SET gateway_type = 'bank_transfer', is_active = FALSE, updated_at = NOW()
      WHERE gateway_type = 'wallet'
    SQL
  end

  # Which methods were wallets is not known any more. Nothing depends on it.
  def down; end
end
