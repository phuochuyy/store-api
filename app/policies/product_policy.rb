# frozen_string_literal: true

class ProductPolicy < BasePolicy
  admin_actions :create, :update, :destroy, :upload_image, :remove_image

  def index?
    authenticated?
  end

  def show?
    authenticated?
  end
end
