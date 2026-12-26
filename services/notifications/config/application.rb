require_relative 'boot'

require 'rails'
%w[active_model active_job active_record action_controller action_mailer action_view].each do |framework|
  require "#{framework}/railtie"
end
Bundler.require(*Rails.groups)

require_relative '../lib/json_log'

# Keeps what customers and administrators are told, and sends the emails about orders. It knows of the store only
# what arrives at POST /events, and only the store talks to it. See "The notification service" in
# docs/architecture.md of the store.
module NotificationService
  class Application < Rails::Application
    config.load_defaults 8.1
    config.api_only = true

    config.active_job.queue_adapter = :solid_queue
    # An email is queued in the transaction that saves the notification: both or none.
    config.active_job.enqueue_after_transaction_commit = false

    config.lograge.enabled = true
    config.lograge.formatter = Lograge::Formatters::Raw.new
    config.lograge.ignore_actions = ['Rails::HealthController#show']
    config.filter_parameters += %i[payload title message authorization]

    # The store and this service prove to each other who they are with it.
    config.x.token = if Rails.env.local?
                       ENV.fetch('NOTIFICATIONS_TOKEN',
                                 'development')
                     else
                       ENV.fetch('NOTIFICATIONS_TOKEN')
                     end

    config.x.store_url = ENV.fetch('STORE_URL', 'http://localhost:3000') # for the links in emails
  end
end
