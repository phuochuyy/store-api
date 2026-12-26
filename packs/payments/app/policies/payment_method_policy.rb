# frozen_string_literal: true

# Any signed-in user lists payment methods; only admins manage them.
class PaymentMethodPolicy < BasePolicy
  admin_actions :create, :update, :destroy, :stats, :validate_config
end
