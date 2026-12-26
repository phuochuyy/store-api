# frozen_string_literal: true

module Traces
  # Stands before the exporter and hides personal data: email addresses anywhere, and in query
  # strings everything named in Rails' `filter_parameters`. SQL arrives without its values already.
  class PrivacyFilter
    QUERY = 'url.query'

    delegate :force_flush, :shutdown, to: :@exporter

    def initialize(exporter)
      @exporter = exporter
    end

    def export(spans, timeout: nil)
      @exporter.export(spans.map { |span| filter(span) }, timeout: timeout)
    end

    private

    def filter(span)
      span.dup.tap do |copy|
        copy.attributes = clean(span.attributes)
        copy.events = span.events&.map { |event| event.dup.tap { |e| e.attributes = clean(event.attributes) } }
      end
    end

    def clean(attributes)
      attributes&.to_h do |name, value|
        value = clean_query(value) if name == QUERY
        [name, value.is_a?(String) ? Logs.clean(value) : value]
      end
    end

    def clean_query(query)
      query.split('&').map do |pair|
        name, value = pair.split('=', 2)
        value ? "#{name}=#{parameters.filter_param(name, value)}" : pair
      end.join('&')
    end

    def parameters
      @parameters ||= ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    end
  end
end
