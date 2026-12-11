# frozen_string_literal: true

class UserPolicy < BasePolicy
  admin_actions :index, :create, :destroy, :revoke_all_tokens

  def show?
    admin? || owner?
  end

  def update?
    admin? || owner?
  end

  private

  def owner?
    user == record
  end
end
