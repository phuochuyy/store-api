# frozen_string_literal: true

module Logs
  # Sidekiq logs a failed job as `info`, where nobody looking for errors finds it.
  module JobErrorHandler
    def self.call(error, context, config)
      job = context[:job] || {}
      about = { class: job['wrapped'] || job['class'], jid: job['jid'], request_id: job['request_id'] }

      Sidekiq::Context.with(about) { config.logger.error(error.full_message(highlight: false)) }
    end
  end
end
