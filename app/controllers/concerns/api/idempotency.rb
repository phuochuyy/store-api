# frozen_string_literal: true

module Api
  # Runs an action once per Idempotency-Key header, as an around_action:
  #
  #   around_action :run_once_per_idempotency_key, only: %i[create]
  #
  # The key, the action's writes and the stored response commit in one transaction. So a crash leaves
  # no trace, and a second request sent meanwhile waits, then gets the first one's response. Only a
  # success is stored: after an error everything is rolled back and the same key can be tried again.
  module Idempotency
    extend ActiveSupport::Concern

    HEADER = 'Idempotency-Key'
    MAX_LENGTH = 255

    private

    def run_once_per_idempotency_key
      key = request.headers[HEADER].to_s.strip
      unless key.length.between?(1, MAX_LENGTH)
        return render_error("#{HEADER} header is required (up to #{MAX_LENGTH} characters)", :bad_request)
      end

      IdempotencyKey.transaction do
        claimed = IdempotencyKey.claim(user: current_user, key: key, request_digest: request_digest)
        next replay_response(key) unless claimed

        yield
        store_response(claimed)
      end
    end

    def store_response(claimed)
      raise ActiveRecord::Rollback unless response.successful?

      claimed.update!(response_status: response.status, response_body: response.body)
    end

    def replay_response(key)
      stored = IdempotencyKey.find_by!(user: current_user, key: key)
      if stored.request_digest != request_digest
        return render_error("#{HEADER} was already used for a different request", :unprocessable_content)
      end

      response.headers['Idempotent-Replayed'] = 'true'
      render json: stored.response_body, status: stored.response_status
    end

    def request_digest
      Digest::SHA256.hexdigest([request.request_method, request.path, request.raw_post].join("\n"))
    end
  end
end
