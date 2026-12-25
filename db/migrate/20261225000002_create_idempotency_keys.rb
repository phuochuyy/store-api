# The response already given to a request, so a retry with the same Idempotency-Key header gets it
# again instead of running the request twice.
class CreateIdempotencyKeys < ActiveRecord::Migration[8.1]
  def change
    create_table :idempotency_keys do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :key, null: false
      t.string :request_digest, null: false, limit: 64
      t.integer :response_status
      t.text :response_body
      t.datetime :expires_at, null: false
      t.timestamps
    end
    add_index :idempotency_keys, %i[user_id key], unique: true
    add_index :idempotency_keys, :expires_at
  end
end
