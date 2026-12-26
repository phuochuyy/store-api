module Api
  module V1
    class CategoriesController < Api::V1::BaseController
      allow_guests only: %i[index show tree]
      reads_from_replica only: %i[index show tree]
      before_action :set_category, only: %i[show update destroy]

      before_action -> { authorize!(action_name, @category || Category) }, only: %i[create update destroy]

      def index
        @categories = Category.with_products_count.order(:name)
        @categories = paginate(@categories, page: params[:page], per_page: params[:per_page] || 10)

        data = {
          categories: @categories.map { |category| serialize(category) },
          pagination: pagination_meta(@categories)
        }

        render_success(data, 'Categories retrieved successfully')
      end

      # The whole tree, for a menu: there are few categories, and a page of them would cut branches off.
      def tree
        by_parent = Category.with_products_count.order(:name).group_by(&:parent_id)

        render_success({ categories: nest(by_parent) }, 'Category tree retrieved successfully')
      end

      def show
        products = policy_scope(Product).in_category(@category.id).limit(10)
        data = {
          category: serialize(@category),
          ancestors: @category.ancestors.map { |category| CategorySerializer.new(category).as_ref },
          children: @category.children.with_products_count.order(:name).map { |category| serialize(category) },
          products: products.map { |product| product_serializer(product) }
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
          data = { category: serialize(@category) }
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
          data = { category: serialize(@category) }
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
        params.expect(category: %i[name description parent_id slug meta_title meta_description])
      end

      def serialize(category)
        CategorySerializer.new(category).as_json
      end

      # Each category with the ones below it under `children`.
      def nest(by_parent, parent_id = nil)
        by_parent.fetch(parent_id, []).map do |category|
          serialize(category).merge(children: nest(by_parent, category.id))
        end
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
