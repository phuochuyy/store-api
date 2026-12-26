ENV['RAILS_ENV'] = 'test'
require_relative '../config/environment'
require 'rspec/rails'
require_relative '../contract/shape'

ActiveRecord::Migration.maintain_test_schema!

# What the store sends and what it expects, which its own specs use too.
module Contract
  FILES = Rails.root.join('contract')
  EVENTS = JSON.parse(FILES.join('events.json').read)
  ANSWERS = JSON.parse(FILES.join('answers.json').read)

  def auth = { 'Authorization' => 'Bearer development' }

  # Sends an event of the contract as the store does, with changes to its payload.
  def send_event(name, changes = {}, uuid: SecureRandom.uuid, occurred_at: Time.current, admin_ids: [1, 2])
    event = { uuid: uuid, name: name, payload: EVENTS.fetch(name).deep_merge(changes.deep_stringify_keys),
              admin_ids: admin_ids, occurred_at: occurred_at }
    post '/events', params: event, as: :json, headers: auth.merge('X-Request-ID' => 'request-1')
  end
end

RSpec.configure do |config|
  config.use_transactional_fixtures = true
  config.infer_spec_type_from_file_location!
  config.include ActiveJob::TestHelper
  config.include ActiveSupport::Testing::TimeHelpers
  config.include Contract
  config.before { ActionMailer::Base.deliveries.clear }
end
