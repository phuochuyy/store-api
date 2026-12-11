# frozen_string_literal: true

module Api
  module V1
    module Payments
      # Inside Api::V1::Payments a bare `Payments::` names this namespace, so the services are
      # referenced as `::Payments::` (KI-037).
      class MethodsController < Api::V1::BaseController
        before_action -> { authorize!(action_name, PaymentMethod) },
                      only: %i[create update destroy stats validate_config]
        before_action :set_payment_method, only: %i[show update destroy stats validate_config]

        # Active payment methods, the ones a customer can pay with.
        def index
          payment_methods = PaymentMethod.active.order(:name)
          payment_methods = payment_methods.by_gateway_type(params[:gateway_type]) if params[:gateway_type].present?

          render_success({ payment_methods: payment_methods.map { |method| payment_method_serializer(method) } },
                         'Payment methods retrieved successfully')
        end

        def show
          render_success({ payment_method: payment_method_serializer(@payment_method) },
                         'Payment method retrieved successfully')
        end

        def create
          result = ::Payments::PaymentMethodCreationService.create_payment_method(payment_method_params)
          return render_service_failure(result) unless result[:success]

          render_success({ payment_method: payment_method_serializer(result[:payment_method]) }, result[:message],
                         :created)
        end

        def update
          result = ::Payments::PaymentMethodCreationService.update_payment_method(@payment_method,
                                                                                  payment_method_params)
          return render_service_failure(result) unless result[:success]

          render_success({ payment_method: payment_method_serializer(result[:payment_method]) }, result[:message])
        end

        # Deactivates rather than deletes: past payments keep their payment method.
        def destroy
          @payment_method.update!(is_active: false)
          render_success({ payment_method: payment_method_serializer(@payment_method) },
                         'Payment method deactivated successfully')
        end

        def stats
          period = params[:period].presence || 'month'
          stats = ::Payments::PaymentMethodAnalyticsService.get_payment_method_stats(@payment_method, period)

          render_success({ payment_method: payment_method_serializer(@payment_method), stats: stats },
                         'Payment method statistics retrieved successfully')
        end

        def calculate_fees
          amount = params[:amount].to_s.to_d
          return render_error('Amount must be positive', :bad_request) unless amount.positive?

          payment_method = PaymentMethod.active.find_by(id: params[:payment_method_id])
          return render_error('Payment method not found', :not_found) unless payment_method

          render_success(fee_breakdown(amount, payment_method), 'Processing fees calculated successfully')
        end

        def validate_config
          result = ::Payments::PaymentMethodValidationService.validate_payment_method_config(@payment_method)

          render_success({
                           payment_method: payment_method_serializer(@payment_method),
                           is_valid: result[:success],
                           errors: Array(result[:errors])
                         }, result[:message])
        end

        private

        def set_payment_method
          @payment_method = PaymentMethod.find_by(id: params[:id])
          render_error('Payment method not found', :not_found) unless @payment_method
        end

        def render_service_failure(result)
          render_error(result[:message] || result[:error], :unprocessable_content,
                       result[:errors] || Array(result[:details]))
        end

        def fee_breakdown(amount, payment_method)
          percentage_fee = (amount * payment_method.processing_fee_percentage / 100).round(2)
          processing_fee = payment_method.calculate_processing_fee(amount)

          {
            original_amount: amount,
            processing_fee: processing_fee,
            total_amount: amount + processing_fee,
            fee_breakdown: { percentage_fee: percentage_fee, fixed_fee: payment_method.processing_fee_fixed },
            payment_method: payment_method_serializer(payment_method)
          }
        end

        def payment_method_params
          params.expect(
            payment_method: [:name,
                             :description,
                             :gateway_type,
                             :processing_fee_percentage,
                             :processing_fee_fixed,
                             :is_active,
                             { gateway_config: {} }]
          )
        end

        def payment_method_serializer(payment_method)
          PaymentMethodSerializer.new(payment_method).as_json
        end
      end
    end
  end
end
