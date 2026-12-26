# The outbox: what happened, saved in the transaction that made it happen, and passed on by a job. The deliveries
# keep a listener from handling an event twice when its job runs again.
class CreateDomainEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :domain_events do |t|
      t.string :name, null: false
      t.jsonb :payload, null: false
      t.string :request_id
      t.datetime :created_at, null: false
      t.datetime :published_at
    end
    add_index :domain_events, :id, where: 'published_at IS NULL', name: 'index_domain_events_waiting'
    add_index :domain_events, :published_at

    create_table :domain_event_deliveries do |t|
      t.references :domain_event, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :subscriber, null: false
      t.datetime :created_at, null: false
    end
    add_index :domain_event_deliveries, %i[domain_event_id subscriber], unique: true, name: 'index_domain_event_deliveries_once'
  end
end
