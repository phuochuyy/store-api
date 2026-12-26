class CreateEventsAndNotifications < ActiveRecord::Migration[8.1]
  def change
    create_table :events do |t|
      t.uuid :uuid, null: false, index: { unique: true }
      t.string :name, null: false
      t.jsonb :payload, null: false
      t.bigint :admin_ids, array: true, null: false, default: []
      t.string :request_id
      t.datetime :occurred_at, null: false
      t.datetime :created_at, null: false, index: true
    end

    create_table :notifications do |t|
      t.bigint :user_id, null: false # a user of the store
      t.string :notification_type, null: false
      t.string :title, null: false
      t.text :message, null: false
      t.boolean :read, null: false, default: false
      t.jsonb :metadata
      t.datetime :read_at
      t.datetime :sent_at
      t.timestamps
      t.index %i[user_id created_at]
      t.index :user_id, name: 'index_notifications_unread', where: 'NOT read'
    end
  end
end
