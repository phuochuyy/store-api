# frozen_string_literal: true

# The PaymentMethod schema of swagger/v1/components/schemas.yaml.
class PaymentMethodSerializer
  def initialize(payment_method)
    @payment_method = payment_method
  end

  def as_json(*)
    {
      id: @payment_method.id,
      name: @payment_method.name,
      description: @payment_method.description,
      gateway_type: @payment_method.gateway_type,
      processing_fee_percentage: @payment_method.processing_fee_percentage,
      processing_fee_fixed: @payment_method.processing_fee_fixed,
      is_active: @payment_method.is_active,
      supports_refunds: @payment_method.supports_refunds?,
      supports_partial_refunds: @payment_method.supports_partial_refunds?,
      gateway_configured: @payment_method.gateway_configured?,
      created_at: @payment_method.created_at,
      updated_at: @payment_method.updated_at
    }
  end
end
