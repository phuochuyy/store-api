# frozen_string_literal: true

class ProductVariantPolicy < BasePolicy
  admin_actions :create, :update, :destroy

  def index?
    authenticated?
  end

  def show?
    authenticated?
  end
end
