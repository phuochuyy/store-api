# The avatar is an Active Storage attachment (User has_one_attached :avatar). The string column was
# never written and shadowed the attachment, so uploading an avatar always failed (KI-042).
class RemoveAvatarFromUsers < ActiveRecord::Migration[8.1]
  def change
    remove_column :users, :avatar, :string
  end
end
