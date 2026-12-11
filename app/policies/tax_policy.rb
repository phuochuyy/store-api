# frozen_string_literal: true

# No model: `authorize!(:rates, :tax)`. Calculating tax is open to any signed-in user.
class TaxPolicy < BasePolicy
  admin_actions :rates
end
