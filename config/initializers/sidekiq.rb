# frozen_string_literal: true

# Sidekiq configuration
# See: https://github.com/sidekiq/sidekiq

Sidekiq.configure_server do |config|
  config.redis = { url: ENV.fetch('REDIS_URL', 'redis://localhost:6379/0') }

  # Configure cron jobs
  schedule_file = Rails.root.join('config', 'schedule.yml')
  if File.exist?(schedule_file)
    Sidekiq::Cron::Job.load_from_hash YAML.load_file(schedule_file)
  end
end

Sidekiq.configure_client do |config|
  config.redis = { url: ENV.fetch('REDIS_URL', 'redis://localhost:6379/0') }
end

# Set Active Job adapter. Specs keep their jobs in memory (config/environments/test.rb).
Rails.application.config.active_job.queue_adapter = :sidekiq unless Rails.env.test?

