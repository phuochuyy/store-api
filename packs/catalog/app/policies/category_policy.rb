# frozen_string_literal: true

class CategoryPolicy < BasePolicy
  admin_actions :create, :update, :destroy

  def index?
    authenticated?
  end

  def show?
    authenticated?
  end
end
