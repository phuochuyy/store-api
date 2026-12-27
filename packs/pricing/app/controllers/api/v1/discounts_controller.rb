module Api
  module V1
    class DiscountsController < Api::V1::BaseController
      # Authorized before the lookup: only admins list or read discount codes (KI-039).
      before_action -> { authorize!(action_name, Discount) }, except: %i[validate]
      before_action :set_discount, only: %i[show update destroy stats generate_codes]

      def index
        filters = extract_filters
        pagination = extract_pagination

        result = ::Discounts::DiscountService.list_discounts(filters: filters, pagination: pagination)

        render_success(result, 'Discounts retrieved successfully')
      end

      def show
        render_success({ discount: DiscountSerializer.new(@discount).as_json }, 'Discount retrieved successfully')
      end

      def create
        validator = DiscountValidator.for(nil, discount_params)

        unless validator.valid?
          return render_error('Validation failed', :unprocessable_content, validator.errors.full_messages)
        end

        result = ::Discounts::DiscountService.create_discount(discount_params)

        if result[:success]
          render_success({ discount: DiscountSerializer.new(result[:discount]).as_json },
                         'Discount created successfully', :created)
        else
          render_error('Discount could not be created', :unprocessable_content, result[:errors])
        end
      end

      def update
        validator = DiscountValidator.for(@discount, discount_params)

        unless validator.valid?
          return render_error('Validation failed', :unprocessable_content, validator.errors.full_messages)
        end

        result = ::Discounts::DiscountService.update_discount(@discount, discount_params)

        if result[:success]
          render_success({ discount: DiscountSerializer.new(result[:discount]).as_json },
                         'Discount updated successfully')
        else
          render_error('Discount could not be updated', :unprocessable_content, result[:errors])
        end
      end

      def destroy
        result = ::Discounts::DiscountService.delete_discount(@discount)

        if result[:success]
          render_success(nil, 'Discount deleted successfully')
        else
          render_error(result[:error], :unprocessable_content)
        end
      end

      def stats
        stats = ::Discounts::DiscountService.get_discount_stats(@discount)
        render_success(stats, 'Discount statistics retrieved successfully')
      end

      def generate_codes
        quantity = params[:quantity]&.to_i || 1
        return render_error('Invalid quantity', :unprocessable_content) if quantity <= 0 || quantity > 100

        result = ::Discounts::DiscountService.generate_discount_codes(@discount, quantity)

        if result[:success]
          render_success({ codes: result[:codes] }, "#{quantity} discount codes generated successfully", :created)
        else
          render_error(result[:error], :unprocessable_content)
        end
      end

      def validate
        code = params[:code]
        order_amount = params[:order_amount].to_s.to_d
        order_items = params[:order_items] || []

        return render_error('Discount code is required', :unprocessable_content) if code.blank?

        result = ::Discounts::DiscountService.validate_discount_code(
          code, order_amount, order_items, user: current_user
        )

        if result[:valid]
          render_success(result, 'Discount code is valid')
        else
          render_error(result[:error], :unprocessable_content)
        end
      end

      private

      def set_discount
        @discount = Discount.find(params[:id])
      rescue ActiveRecord::RecordNotFound
        render_error('Discount not found', :not_found)
      end

      def discount_params
        params.expect(
          discount: %i[name description discount_type value minimum_amount
                       maximum_discount usage_limit usage_limit_per_customer start_date end_date
                       is_active code applies_to applies_to_ids conditions]
        )
      end

      def extract_filters
        {
          discount_type: params[:discount_type],
          is_active: params[:is_active],
          search: params[:search],
          code: params[:code],
          date_from: params[:date_from],
          date_to: params[:date_to]
        }.compact
      end
    end
  end
end
