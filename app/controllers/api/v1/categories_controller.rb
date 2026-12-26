module Api
  module V1
    class CategoriesController < Api::V1::BaseController
      before_action :set_category, only: %i[show update destroy]

      before_action -> { authorize!(action_name, @category || Category) }, only: %i[create update destroy]

      def index
        @categories = Category.with_products_count.order(:name)
        @categories = paginate(@categories, page: params[:page], per_page: params[:per_page] || 10)

        data = {
          categories: @categories.map { |category| category_serializer(category) },
          pagination: pagination_meta(@categories)
        }

        render_success(data, 'Categories retrieved successfully')
      end

      def show
        data = {
          category: category_serializer(@category),
          products: policy_scope(Product).where(category: @category).limit(10).map do |product|
            product_serializer(product)
          end
        }

        render_success(data, 'Category retrieved successfully')
      end

      def create
        validator = CategoryValidator.for(nil, category_params)
        unless validator.valid?
          return render_error('Validation failed', :unprocessable_content, validator.errors.full_messages)
        end

        @category = Category.new(category_params)

        if @category.save
          data = { category: category_serializer(@category) }
          render_success(data, 'Category created successfully', :created)
        else
          render_error('Category could not be created', :unprocessable_content, @category.errors.full_messages)
        end
      end

      def update
        validator = CategoryValidator.for(@category, category_params)
        unless validator.valid?
          return render_error('Validation failed', :unprocessable_content, validator.errors.full_messages)
        end

        if @category.update(category_params)
          data = { category: category_serializer(@category) }
          render_success(data, 'Category updated successfully')
        else
          render_error('Category could not be updated', :unprocessable_content, @category.errors.full_messages)
        end
      end

      def destroy
        return render_success(nil, 'Category deleted successfully') if @category.destroy

        render_error('Category could not be deleted', :unprocessable_content, @category.errors.full_messages)
      end

      private

      def set_category
        @category = Category.lookup(params[:id])
        render_error('Category not found', :not_found) unless @category
      end

      def category_params
        params.expect(category: %i[name description slug meta_title meta_description])
      end

      def category_serializer(category)
        {
          id: category.id,
          name: category.name,
          slug: category.slug,
          description: category.description,
          meta_title: category.meta_title,
          meta_description: category.meta_description,
          products_count: category.products_count,
          created_at: category.created_at,
          updated_at: category.updated_at
        }
      end

      def product_serializer(product)
        {
          id: product.id,
          name: product.name,
          slug: product.slug,
          price: product.price,
          stock_quantity: product.stock_quantity
        }
      end
    end
  end
end
