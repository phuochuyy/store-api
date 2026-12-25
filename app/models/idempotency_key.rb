# frozen_string_literal: true

# One successful request made with an Idempotency-Key header, and its response (see Api::Idempotency).
class IdempotencyKey < ApplicationRecord
  TTL = 24.hours

  belongs_to :user

  scope :expired, -> { where(expires_at: ..Time.current) }

  # Takes the key inside the caller's transaction. Returns nil when it is already used. If another
  # request holds it and has not committed yet, the insert waits for that request to finish.
  def self.claim(user:, key:, request_digest:)
    where(user: user, key: key).expired.delete_all
    # The unique index decides who gets the key, not a validation.
    # rubocop:disable-next Rails/SkipsModelValidations
    inserted = insert({ user_id: user.id, key: key, request_digest: request_digest, expires_at: TTL.from_now },
                      unique_by: %i[user_id key], returning: :id)
    find(inserted.rows.first.first) if inserted.rows.any?
  end
end
