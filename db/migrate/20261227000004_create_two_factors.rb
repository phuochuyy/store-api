# The second factor of an admin: what an authenticator app and the shop both know, and the recovery codes.
class CreateTwoFactors < ActiveRecord::Migration[8.1]
  def change
    create_table :two_factors do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.text :secret, null: false
      t.datetime :enabled_at
      t.bigint :last_code_at
      t.string :recovery_code_digests, array: true, null: false, default: []
      t.integer :failed_attempts, null: false, default: 0
      t.datetime :locked_until
      t.timestamps
    end
  end
end
