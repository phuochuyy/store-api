# frozen_string_literal: true

class ProductPolicy < BasePolicy
  admin_actions :create, :update, :destroy, :upload_image, :remove_image

  class Scope < BasePolicy::Scope
    def resolve
      user&.admin? ? scope.all : scope.active
    end
  end

  def index?
    authenticated?
  end

  def show?
    authenticated?
  end
end
