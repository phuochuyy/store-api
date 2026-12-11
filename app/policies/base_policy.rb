# frozen_string_literal: true

# Every controller authorizes through a policy: `authorize!(action, record_or_class)` in a
# before_action, and `policy_scope(Model)` to load records the user may reach. A record outside
# the scope answers 404, so its existence is not confirmed to other users.
#
# A policy without a model (statistics, shipping, tax) is looked up from a symbol:
# `authorize!(:dashboard, :statistics)` uses StatisticsPolicy.
class BasePolicy
  ADMIN_REQUIRED = 'Admin access required'
  ACCESS_DENIED = 'Access denied'

  class_attribute :admin_only_actions, instance_writer: false, default: Set.new.freeze

  # Declares actions that only admins may take. Denying one answers "Admin access required".
  def self.admin_actions(*actions)
    names = actions.map(&:to_s)
    names.each { |name| define_method(:"#{name}?") { admin? } }
    self.admin_only_actions = (admin_only_actions | names).freeze
  end

  attr_reader :user, :record

  def initialize(user, record)
    @user = user
    @record = record
  end

  def index?
    false
  end

  def show?
    false
  end

  def create?
    false
  end

  def update?
    false
  end

  def destroy?
    false
  end

  # The message of the 403 sent when +action+ is denied.
  def denial_message(action)
    admin_only_actions.include?(action.to_s) ? ADMIN_REQUIRED : ACCESS_DENIED
  end

  # The records a user may reach: every record for admins, none otherwise. Policies of
  # records that belong to a user narrow it to the user's own.
  class Scope
    attr_reader :user, :scope

    def initialize(user, scope)
      @user = user
      @scope = scope
    end

    def resolve
      user&.admin? ? scope.all : scope.none
    end
  end

  private

  def admin?
    user&.admin?
  end

  def owner?
    user == record.user
  end

  def authenticated?
    user.present?
  end
end
