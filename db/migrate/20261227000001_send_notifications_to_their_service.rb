# The notification service has a database of its own. The table notifications stays until its rows are copied (see
# docs/operations.md, "Notification service"), but no longer keeps a user from being deleted.
class SendNotificationsToTheirService < ActiveRecord::Migration[8.1]
  def change
    remove_foreign_key :notifications, :users
    # Names an event outside this database: the ids start again when it is created anew.
    add_column :domain_events, :uuid, :uuid, null: false, default: -> { 'gen_random_uuid()' }
  end
end
