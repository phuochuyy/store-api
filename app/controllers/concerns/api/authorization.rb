# frozen_string_literal: true

module Api
  module Authorization
    extend ActiveSupport::Concern

    # Raised on a denied check and rendered as 403. Raising (rather than rendering and
    # returning) stops the whole action wherever authorize! is called.
    class NotAuthorizedError < StandardError; end

    included do
      # Declared after ErrorHandling's catch-all StandardError handler, so it is matched first.
      rescue_from NotAuthorizedError, with: :render_forbidden
    end

    private

    # +resource+ may be a record (`@variant`), a model class (`ProductVariant`, e.g. for create)
    # or a symbol naming a policy without a model (`:statistics`). See BasePolicy.
    def authorize!(action, resource)
      result = Auth::TokenValidationService.authorize(current_user, resource, action)
      raise NotAuthorizedError, result[:error] unless result[:success]
    end

    # The records of +model+ the current user may reach, from "#{model}Policy::Scope".
    def policy_scope(model)
      "#{model.name}Policy::Scope".constantize.new(current_user, model).resolve
    end

    def render_forbidden(exception)
      render_error(exception.message, :forbidden)
    end
  end
end
