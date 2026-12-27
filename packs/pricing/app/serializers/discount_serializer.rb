class DiscountSerializer < ActiveModel::Serializer
  attributes :id, :name, :description, :discount_type, :value, :minimum_amount,
             :maximum_discount, :usage_limit, :usage_limit_per_customer, :used_count, :start_date, :end_date,
             :is_active, :code, :applies_to, :applies_to_ids, :conditions,
             :created_at, :updated_at

  attribute :is_available, key: :is_available
  attribute :is_current, key: :is_current
  attribute :is_expired, key: :is_expired
  attribute :within_usage_limit, key: :within_usage_limit

  def is_available
    object.available?
  end

  def is_current
    object.current?
  end

  def is_expired
    object.expired?
  end

  def within_usage_limit
    object.within_usage_limit?
  end

  def conditions
    return nil if object.conditions.blank?

    if object.conditions.is_a?(String)
      JSON.parse(object.conditions)
    else
      object.conditions
    end
  rescue JSON::ParserError
    object.conditions
  end
end
