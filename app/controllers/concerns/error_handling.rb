# frozen_string_literal: true

module ErrorHandling
  extend ActiveSupport::Concern

  # rescue_from handlers are matched from the LAST declared to the first, so the catch-all
  # StandardError handler must come first; otherwise it shadows every specific handler below.
  included do
    rescue_from StandardError, with: :internal_server_error
    rescue_from ActiveRecord::RecordNotFound, with: :record_not_found
    rescue_from ActiveRecord::RecordInvalid, with: :record_invalid
    rescue_from ActionController::ParameterMissing, with: :parameter_missing
    rescue_from ActionDispatch::Http::Parameters::ParseError, with: :invalid_json

    before_action :refuse_null_characters
  end

  private

  # The exception message contains the SQL conditions, so it is not echoed to the client.
  def record_not_found(exception)
    render_error("#{exception.model || 'Record'} not found", :not_found)
  end

  def record_invalid(exception)
    render_error('Validation failed', :unprocessable_content, exception.record.errors.full_messages)
  end

  def parameter_missing(exception)
    render_error('Missing parameter', :bad_request, exception.message)
  end

  def invalid_json
    render_error('The request body is not valid JSON', :bad_request)
  end

  # PostgreSQL cannot store or compare them, so they would end in a 500.
  def refuse_null_characters
    render_error('Null characters are not allowed', :bad_request) if null_character?(request.parameters)
  end

  def null_character?(value)
    case value
    when String then value.include?("\0")
    when Array then value.any? { |item| null_character?(item) }
    when Hash then value.any? { |key, item| null_character?(key) || null_character?(item) }
    end
  end

  def internal_server_error(exception)
    ErrorReport.call(exception, 'Internal Server Error')

    message = Rails.env.local? ? exception.message : 'Something went wrong'
    render_error(message, :internal_server_error)
  end
end
