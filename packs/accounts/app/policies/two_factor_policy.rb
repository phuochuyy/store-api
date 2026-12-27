# frozen_string_literal: true

# Only admins have a second factor. Each manages their own.
class TwoFactorPolicy < BasePolicy
  admin_actions :recovery_codes, :reset
end
