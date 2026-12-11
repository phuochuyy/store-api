class AddTokenVersionToUsers < ActiveRecord::Migration[8.1]
  def change
    reversible do |direction|
      # Codes issued by older servers were exposed in the public reset response.
      direction.up { execute "UPDATE password_reset_tokens SET used = TRUE WHERE expires_at > CURRENT_TIMESTAMP" }
    end
    add_column :users, :token_version, :bigint, default: 0, null: false
  end
end
