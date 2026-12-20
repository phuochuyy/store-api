# frozen_string_literal: true

class DiscountPolicy < BasePolicy
  admin_actions :create, :update, :destroy, :stats, :generate_codes

  def index?
    authenticated?
  end

  def show?
    authenticated?
  end

  def validate?
    authenticated?
  end
end
