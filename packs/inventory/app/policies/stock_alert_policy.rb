# frozen_string_literal: true

class StockAlertPolicy < BasePolicy
  admin_actions :index, :show, :update, :destroy
end
