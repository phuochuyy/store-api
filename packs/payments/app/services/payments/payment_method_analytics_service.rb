# frozen_string_literal: true

module Payments
  class PaymentMethodAnalyticsService
    class << self
      # @param payment_method [PaymentMethod] Payment method to analyze
      # @param period [String] Time period for statistics
      # @return [Hash] Payment method statistics
      def get_payment_method_stats(payment_method, period = 'month')
        return {} unless payment_method

        start_date = calculate_start_date(period)
        payments = payment_method.payments.where(created_at: start_date..)

        {
          total_transactions: payments.count,
          successful_transactions: payments.successful.count,
          failed_transactions: payments.failed.count,
          total_amount: payments.successful.sum(:amount),
          average_transaction_amount: calculate_average_amount(payments.successful),
          success_rate: calculate_success_rate(payments),
          refund_rate: calculate_refund_rate(payments),
          period: period,
          start_date: start_date,
          end_date: Time.current
        }
      end

      private

      def calculate_start_date(period)
        case period
        when 'day'
          1.day.ago
        when 'week'
          1.week.ago
        when 'year'
          1.year.ago
        else
          1.month.ago # Default to month
        end
      end

      # A decimal, like every money amount in the API (serialized as a string).
      def calculate_average_amount(payments)
        return BigDecimal(0) if payments.empty?

        (payments.sum(:amount) / payments.count).round(2)
      end

      def calculate_success_rate(payments)
        return 0 if payments.empty?

        (payments.successful.count.to_f / payments.count * 100).round(2)
      end

      def calculate_refund_rate(payments)
        return 0 if payments.empty?

        (payments.refunded.count.to_f / payments.count * 100).round(2)
      end
    end
  end
end
