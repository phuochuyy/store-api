# frozen_string_literal: true

module Api
  module V1
    module Products
      class ProductsController < Api::V1::BaseController
        skip_before_action :authenticate_user!, only: %i[index show search]
        before_action :identify_user, only: %i[index show search]
        before_action :authenticate_user!,
                      only: %i[create update destroy upload_image remove_image add_to_wishlist remove_from_wishlist]
        reads_from_replica only: %i[index show search]
        before_action :set_product,
                      only: %i[show update destroy upload_image remove_image add_to_wishlist remove_from_wishlist]
        before_action -> { authorize!(action_name, @product || Product) },
                      only: %i[create update destroy upload_image remove_image]

        def index
          filters = extract_filters
          pagination = extract_pagination

          result = ::Products::ProductService.list_products(filters: filters, pagination: pagination,
                                                            viewer: current_user)

          render_success(result, 'Products retrieved successfully')
        end

        def show
          result = ::Products::ProductService.find_product(@product.id, viewer: current_user)
          render_success(result, 'Product retrieved successfully')
        end

        def search
          filters = extract_filters
          pagination = extract_pagination

          result = ::Products::ProductService.search_products(
            filters: filters, pagination: pagination, viewer: current_user,
            facets: ActiveModel::Type::Boolean.new.cast(params[:facets])
          )

          render_success(result, 'Products search completed successfully')
        end

        def create
          validator = ProductValidator.for(nil, product_params)

          unless validator.valid?
            return render_error('Validation failed', :unprocessable_content, validator.errors.full_messages)
          end

          result = ::Products::ProductService.create_product(product_params)

          if result[:success]
            render_success(result.except(:success), 'Product created successfully', :created)
          else
            render_error(result[:error], :unprocessable_content)
          end
        end

        def update
          validator = ProductValidator.for(@product, product_params)

          unless validator.valid?
            return render_error('Validation failed', :unprocessable_content, validator.errors.full_messages)
          end

          result = ::Products::ProductService.update_product(@product.id, product_params)

          if result[:success]
            render_success(result.except(:success), 'Product updated successfully')
          else
            render_error(result[:error], :unprocessable_content)
          end
        end

        def destroy
          result = ::Products::ProductService.delete_product(@product.id)

          if result[:success]
            render_success({}, 'Product deleted successfully')
          else
            render_error(result[:error], :unprocessable_content)
          end
        end

        def upload_image
          image = params[:image]
          unless image.respond_to?(:content_type) && image.content_type.to_s.start_with?('image/')
            return render_error('An image file is required', :unprocessable_content)
          end

          if @product.image.attached?
            return render_error('Product already has an image. Remove existing image first.', :unprocessable_content)
          end

          @product.image.attach(image)
          render_success({}, 'Image uploaded successfully')
        end

        def remove_image
          return render_error('Product has no image to remove.', :unprocessable_content) unless @product.image.attached?

          @product.image.purge
          render_success({}, 'Image removed successfully')
        end

        def add_to_wishlist
          existing_wishlist = current_user.product_wishlists.find_by(product: @product)
          return render_error('Product already in wishlist', :unprocessable_content) if existing_wishlist

          wishlist = current_user.product_wishlists.build(product: @product)

          if wishlist.save
            render_success({ wishlist: { id: wishlist.id, product_id: @product.id } },
                           'Product added to wishlist successfully')
          else
            render_error('Failed to add product to wishlist', :unprocessable_content, wishlist.errors.full_messages)
          end
        end

        def remove_from_wishlist
          wishlist = current_user.product_wishlists.find_by(product: @product)
          return render_error('Product not in wishlist', :not_found) unless wishlist

          wishlist.destroy
          render_success(nil, 'Product removed from wishlist successfully')
        end

        private

        # A draft or archived product answers 404 to customers, so its existence is not confirmed.
        def set_product
          @product = policy_scope(Product).lookup(params[:id])
          render_error('Product not found', :not_found) unless @product
        end

        def product_params
          params.expect(product: %i[name description price stock_quantity brand_id category_id
                                    specifications status slug meta_title meta_description])
        end

        def extract_filters
          {
            search: params[:search],
            brand_id: ids_param(:brand_id),
            category_id: ids_param(:category_id),
            min_price: params[:min_price],
            max_price: params[:max_price],
            in_stock: params[:in_stock],
            status: (params[:status] if current_user&.admin?)
          }.compact
        end

        # One id, or several separated by commas.
        def ids_param(name)
          Array.wrap(params[name]).grep(String).flat_map { |ids| ids.split(',') }.presence
        end
      end
    end
  end
end
