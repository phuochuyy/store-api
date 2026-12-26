# frozen_string_literal: true

# No model: `authorize!(:zones, :shipping)`. Calculating a cost and listing methods is open to
# any signed-in user.
class ShippingPolicy < BasePolicy
  admin_actions :zones
end
