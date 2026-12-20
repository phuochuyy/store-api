# frozen_string_literal: true

class PromotionPolicy < BasePolicy
  admin_actions :create, :update, :destroy, :stats

  def index?
    authenticated?
  end

  def show?
    authenticated?
  end

  def apply?
    authenticated?
  end

  def applicable?
    authenticated?
  end
end
