# frozen_string_literal: true

# Shared by the validators that check request params before they reach a model. On update, build
# the validator with the record: the params are checked merged over its current values, so a
# partial update only sends the fields that change.
module ParamsValidator
  extend ActiveSupport::Concern

  included do
    include ActiveModel::Model
    include ActiveModel::Attributes
  end

  class_methods do
    def for(record, params)
      new(current_values(record).merge(params.to_h.stringify_keys))
    end

    private

    # JSON columns hold a Hash or an Array; the validators take them as the JSON text a client sends.
    def current_values(record)
      return {} unless record

      record.attributes.slice(*attribute_names).transform_values do |value|
        value.is_a?(Hash) || value.is_a?(Array) ? value.to_json : value
      end
    end
  end
end
