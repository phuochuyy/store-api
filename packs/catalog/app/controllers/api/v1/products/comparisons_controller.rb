# frozen_string_literal: true

module Api
  module V1
    module Products
      class ComparisonsController < Api::V1::BaseController
        before_action :authenticate_user!
        before_action :set_comparison, only: %i[show update destroy]

        def index
          @comparisons = current_user.product_comparisons.with_products
          @comparisons = paginate(@comparisons, page: params[:page], per_page: params[:per_page] || 10)

          data = {
            comparisons: @comparisons.map { |comparison| comparison_serializer(comparison) },
            pagination: pagination_meta(@comparisons)
          }

          render_success(data, 'Product comparisons retrieved successfully')
        end

        def show
          render_success({ comparison: comparison_serializer(@comparison) },
                         'Product comparison retrieved successfully')
        end

        def create
          product_ids = params[:product_ids] || []
          validation_result = validate_product_ids_for_comparison(product_ids)
          return validation_result if validation_result

          products = find_products_for_comparison(product_ids)
          return products unless products.is_a?(ActiveRecord::Relation)

          build_and_save_comparison(product_ids)
        end

        def update
          product_ids = params[:product_ids] || []
          validation_result = validate_product_ids_for_comparison(product_ids)
          return validation_result if validation_result

          products = find_products_for_comparison(product_ids)
          return products unless products.is_a?(ActiveRecord::Relation)

          update_comparison_products(product_ids)
        end

        def destroy
          @comparison.destroy
          render_success(nil, 'Product comparison deleted successfully')
        end

        def my_comparisons
          @comparisons = current_user.product_comparisons.with_products

          data = {
            comparisons: @comparisons.map { |comparison| comparison_serializer(comparison) },
            total_count: @comparisons.count
          }

          render_success(data, 'My product comparisons retrieved successfully')
        end

        private

        def validate_product_ids_for_comparison(product_ids)
          return render_error('At least 2 products are required for comparison', :bad_request) if product_ids.length < 2
          return render_error('Maximum 5 products can be compared', :bad_request) if product_ids.length > 5

          nil
        end

        def find_products_for_comparison(product_ids)
          products = Product.active.where(id: product_ids)
          return render_error('One or more products not found', :not_found) if products.count != product_ids.length

          products
        end

        def build_and_save_comparison(product_ids)
          @comparison = current_user.product_comparisons.build
          @comparison.product_ids_array = product_ids

          if @comparison.save
            render_success({ comparison: comparison_serializer(reloaded_comparison) },
                           'Product comparison created successfully', :created)
          else
            render_error('Failed to create product comparison', :unprocessable_content,
                         @comparison.errors.full_messages)
          end
        end

        def update_comparison_products(product_ids)
          saved = ProductComparison.transaction do
            @comparison.product_ids_array = product_ids
            @comparison.save || raise(ActiveRecord::Rollback)
          end
          if saved
            render_success({ comparison: comparison_serializer(reloaded_comparison) },
                           'Product comparison updated successfully')
          else
            render_error('Failed to update product comparison', :unprocessable_content,
                         @comparison.errors.full_messages)
          end
        end

        # Another user's comparison answers 404, so its existence is not confirmed.
        def set_comparison
          comparisons = current_user.product_comparisons
          comparisons = comparisons.with_products if action_name == 'show'
          @comparison = comparisons.find_by(id: params[:id])
          render_error('Product comparison not found', :not_found) unless @comparison
        end

        # The saved comparison with its products preloaded: the items just built hold product ids only.
        def reloaded_comparison
          current_user.product_comparisons.with_products.find(@comparison.id)
        end

        def comparison_serializer(comparison)
          products = comparison.ordered_products

          {
            id: comparison.id,
            products: serialize_comparison_products(products),
            created_at: comparison.created_at,
            updated_at: comparison.updated_at
          }
        end

        def serialize_comparison_products(products)
          products.map { |product| serialize_comparison_product(product) }
        end

        def serialize_comparison_product(product)
          {
            id: product.id,
            name: product.name,
            description: product.description,
            price: product.price,
            stock_quantity: product.stock_quantity,
            brand: serialize_product_brand(product.brand),
            category: serialize_product_category(product.category),
            image_url: product.image.attached? ? url_for(product.image) : nil
          }
        end

        def serialize_product_brand(brand)
          return nil unless brand

          { id: brand.id, name: brand.name }
        end

        def serialize_product_category(category)
          return nil unless category

          { id: category.id, name: category.name }
        end
      end
    end
  end
end
