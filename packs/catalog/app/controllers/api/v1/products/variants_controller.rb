# frozen_string_literal: true

module Api
  module V1
    module Products
      class VariantsController < Api::V1::BaseController
        allow_guests only: %i[index show]
        reads_from_replica only: %i[index show]
        before_action :set_product
        before_action :set_variant, only: %i[show update destroy]

        before_action -> { authorize!(action_name, @variant || ProductVariant) }, only: %i[create update destroy]

        # GET /api/v1/products/:product_id/variants
        def index
          variants = @product.product_variants.active.ordered.includes(:variant_options)
          render_success(variants.map { |v| variant_serializer(v) }, 'Variants retrieved successfully')
        end

        # GET /api/v1/products/:product_id/variants/:id
        def show
          render_success(variant_serializer(@variant), 'Variant retrieved successfully')
        end

        # POST /api/v1/products/:product_id/variants
        def create
          variant = @product.product_variants.build(variant_params)
          if variant.save
            render_success(variant_serializer(variant), 'Variant created successfully', :created)
          else
            render_error('Failed to create variant', :unprocessable_content, variant.errors.full_messages)
          end
        end

        # PATCH /api/v1/products/:product_id/variants/:id
        def update
          result = ::Products::UpdateService.call(@variant, variant_params(:stock_change, :stock_quantity_was),
                                                  by: current_user)
          if result[:success]
            render_success(variant_serializer(@variant), 'Variant updated successfully')
          else
            render_error('Failed to update variant', result[:status], result[:errors])
          end
        end

        # DELETE /api/v1/products/:product_id/variants/:id
        def destroy
          if @variant.destroy
            render_success(nil, 'Variant deleted successfully')
          else
            render_error('Failed to delete variant', :unprocessable_content, @variant.errors.full_messages)
          end
        end

        private

        def set_product
          @product = policy_scope(Product).lookup(params[:product_id])
          render_error('Product not found', :not_found) unless @product
        end

        def set_variant
          variants = @product.product_variants
          variants = variants.active unless current_user&.admin? # like the list
          @variant = variants.find_by(id: params[:id])
          render_error('Variant not found', :not_found) unless @variant
        end

        def variant_params(*more)
          params.require(:variant).permit(:name, :sku, :price, :stock_quantity, :is_active, :position, *more,
                                          variant_options_attributes: %i[id option_type option_value _destroy])
        end

        def variant_serializer(variant)
          {
            id: variant.id,
            name: variant.name,
            sku: variant.sku,
            price: variant.price, # BigDecimal, serialized as a string like Product#price
            stock_quantity: variant.stock_quantity,
            is_active: variant.is_active,
            in_stock: variant.in_stock?,
            display_name: variant.variant_display_name,
            options: variant.variant_options.map do |opt|
              {
                type: opt.option_type,
                value: opt.option_value
              }
            end
          }
        end
      end
    end
  end
end
