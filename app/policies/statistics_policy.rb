# frozen_string_literal: true

# No model: `authorize!(:dashboard, :statistics)`.
class StatisticsPolicy < BasePolicy
  admin_actions :dashboard, :inventory, :sales
end
