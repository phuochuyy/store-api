# Revoked tokens are now in DynamoDB, by an id that this table does not have, so they cannot be copied. The sessions
# they may belong to end instead: otherwise a refresh token that was used before the move would work again. A row
# without a user may belong to anybody.
class MoveRevokedTokensToDynamoDb < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL.squish
      UPDATE users SET token_version = token_version + 1
      WHERE EXISTS (
        SELECT 1 FROM jwt_blacklist_tokens AS revoked
        WHERE revoked.expires_at > (now() AT TIME ZONE 'utc') AND (revoked.user_id IS NULL OR revoked.user_id = users.id)
      )
    SQL
    drop_table :jwt_blacklist_tokens
  end

  def down
    create_table :jwt_blacklist_tokens do |t|
      t.datetime :expires_at, null: false
      t.references :user, foreign_key: { on_delete: :nullify }
      t.string :token_type, default: 'access'
      t.text :reason
      t.timestamps
      t.string :token_digest, limit: 64, null: false
      t.index :expires_at
      t.index :token_digest, unique: true
      t.index :token_type
    end
  end
end
