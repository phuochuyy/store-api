# frozen_string_literal: true

module Api
  module V1
    module Payments
      class PaymentsController < Api::V1::BaseController
        # admin_only! first, so a customer gets 403 on admin actions without the payment being looked up.
        before_action :admin_only!, only: %i[index update destroy refund confirm record_manual_refund]
        before_action :set_payment, only: %i[show update destroy refund confirm record_manual_refund]
        before_action :set_order, only: %i[create]
        before_action :reject_status_change, only: %i[update]

        def index
          @payments = build_payments_query
          data = build_payments_response
          render_success(data, 'Payments retrieved successfully')
        end

        def show
          data = {
            payment: payment_serializer(@payment),
            order: order_serializer(@payment.order),
            payment_method: payment_method_serializer(@payment.payment_method)
          }

          render_success(data, 'Payment retrieved successfully')
        end

        def create
          validation_result = validate_payment_creation
          return validation_result if validation_result

          payment_method = find_payment_method
          return payment_method unless payment_method.is_a?(PaymentMethod)

          process_payment_creation(payment_method)
        end

        def validate_payment_creation
          return render_error('Order not found', :not_found) unless @order
          return render_error('Order cannot be paid', :unprocessable_content) unless @order.can_be_paid?

          nil
        end

        def find_payment_method
          payment_method = PaymentMethod.find_by(id: payment_params[:payment_method_id])
          return render_error('Payment method not found', :not_found) unless payment_method

          payment_method
        end

        def process_payment_creation(payment_method)
          result = ::Payments::PaymentProcessorService.process_payment(
            order: @order,
            payment_method: payment_method,
            payment_data: payment_params[:payment_data] || {}
          )

          if result[:success]
            data = build_payment_creation_data(result[:payment])
            render_success(data, result[:message] || 'Payment processed successfully', :created)
          else
            render_error(result[:error], :unprocessable_content, result[:details])
          end
        end

        def build_payment_creation_data(payment)
          {
            payment: payment_serializer(payment),
            order: order_serializer(@order)
          }
        end

        def update
          if @payment.update(payment_update_params)
            data = { payment: payment_serializer(@payment) }
            render_success(data, 'Payment updated successfully')
          else
            render_error('Payment could not be updated', :unprocessable_content, @payment.errors.full_messages)
          end
        end

        def destroy
          if @payment.pending?
            @payment.destroy
            render_success(nil, 'Payment deleted successfully')
          else
            render_error('Only pending payments can be deleted', :unprocessable_content)
          end
        end

        def refund
          return render_error('Payment cannot be refunded', :unprocessable_content) unless @payment.can_be_refunded?

          refund_amount = refund_params[:amount].nil? ? nil : refund_params[:amount].to_f
          return render_error('Refund amount is required', :unprocessable_content) if refund_amount.nil?
          return render_error('Refund amount must be positive', :unprocessable_content) if refund_amount <= 0

          refund_reason = refund_params[:reason]

          result = ::Payments::PaymentProcessorService.refund_payment(
            payment: @payment,
            amount: refund_amount,
            reason: refund_reason
          )

          if result[:success]
            @payment.reload
            data = { payment: payment_serializer(@payment) }
            render_success(data, result[:message] || 'Refund processed successfully')
          else
            render_error(result[:error], :unprocessable_content, result[:details])
          end
        end

        def record_manual_refund
          unless ::Payments::OfflinePaymentService.record_refund(payment: @payment, admin: current_user)
            return render_error('Only collected offline payments can be refunded manually', :unprocessable_content)
          end

          render_success({ payment: payment_serializer(@payment) }, 'Full manual refund recorded')
        end

        def confirm
          result = ::Payments::PaymentProcessorService.confirm_offline_payment(payment: @payment,
                                                                               confirmed_by: current_user)
          return render_error(result[:error], :unprocessable_content) unless result[:success]

          render_success({ payment: payment_serializer(@payment.reload) }, result[:message])
        end

        private

        def build_payments_query
          payments = Payment.includes(:order, :payment_method)
                            .recent
                            .page(params[:page])
                            .per(params[:per_page] || 20)

          apply_payment_filters(payments)
        end

        def apply_payment_filters(payments)
          payments = apply_status_filter(payments)
          payments = apply_payment_method_filter(payments)
          apply_date_range_filter(payments)
        end

        def apply_status_filter(payments)
          return payments if params[:status].blank?

          payments.by_status(params[:status])
        end

        def apply_payment_method_filter(payments)
          return payments if params[:payment_method_id].blank?

          payments.by_payment_method(params[:payment_method_id])
        end

        def apply_date_range_filter(payments)
          return payments unless params[:start_date].present? && params[:end_date].present?

          start_date = Date.parse(params[:start_date])
          end_date = Date.parse(params[:end_date])
          payments.where(created_at: start_date.beginning_of_day..end_date.end_of_day)
        end

        def build_payments_response
          {
            payments: @payments.map { |payment| payment_serializer(payment) },
            pagination: {
              current_page: @payments.current_page,
              total_pages: @payments.total_pages,
              total_count: @payments.total_count,
              per_page: @payments.limit_value
            }
          }
        end

        # Customers only see payments of their own orders. Another user's payment answers 404,
        # not 403, so its existence is not confirmed.
        def set_payment
          @payment = Payment.find_by(id: params[:id])
          return if @payment && (current_user.admin? || @payment.order.user_id == current_user.id)

          render_error('Payment not found', :not_found)
        end

        def set_order
          @order = Order.find_by(id: params[:order_id])
          return unless @order
          # Customer can only pay for their own order; admin can pay for any
          return if current_user&.admin?

          render_error('Order not found', :not_found) if @order.user_id != current_user&.id
        end

        def payment_params
          params.expect(
            payment: [:payment_method_id,
                      { payment_data: {} }]
          )
        end

        # Annotations only. status and transaction_id come from the gateway (create) or the
        # refund action, which keep the order's payment_status in step.
        def payment_update_params
          params.expect(payment: [:gateway_response, :failure_reason, { metadata: {} }])
        end

        # Refused rather than silently ignored, so an admin is not told "updated" for a no-op.
        def reject_status_change
          payment = params[:payment]
          return unless payment.respond_to?(:key?) && (payment.key?(:status) || payment.key?(:transaction_id))

          render_error('Payment status cannot be set directly', :unprocessable_content,
                       ['Payments are completed by the gateway; use the refund action to refund'])
        end

        def refund_params
          params.expect(refund: %i[amount reason])
        end

        def payment_serializer(payment)
          {
            id: payment.id,
            amount: payment.amount,
            processing_fee: payment.processing_fee,
            total_amount: payment.total_amount,
            status: payment.status,
            transaction_id: payment.transaction_id,
            currency: payment.currency,
            processed_at: payment.processed_at,
            failure_reason: payment.failure_reason,
            created_at: payment.created_at,
            updated_at: payment.updated_at,
            payment_method: serialize_payment_method(payment.payment_method),
            order: serialize_payment_order(payment.order)
          }
        end

        def serialize_payment_method(payment_method)
          {
            id: payment_method.id,
            name: payment_method.name,
            gateway_type: payment_method.gateway_type
          }
        end

        def serialize_payment_order(order)
          {
            id: order.id,
            customer_name: order.customer_name,
            customer_email: order.customer_email,
            total_amount: order.total_amount,
            status: order.status
          }
        end

        def order_serializer(order)
          {
            id: order.id,
            customer_name: order.customer_name,
            customer_email: order.customer_email,
            customer_phone: order.customer_phone,
            total_amount: order.total_amount,
            status: order.status,
            payment_status: order.payment_status,
            total_paid_amount: order.total_paid_amount,
            created_at: order.created_at,
            updated_at: order.updated_at
          }
        end

        def payment_method_serializer(payment_method)
          {
            id: payment_method.id,
            name: payment_method.name,
            description: payment_method.description,
            gateway_type: payment_method.gateway_type,
            processing_fee_percentage: payment_method.processing_fee_percentage,
            processing_fee_fixed: payment_method.processing_fee_fixed,
            is_active: payment_method.is_active
          }
        end
      end
    end
  end
end
