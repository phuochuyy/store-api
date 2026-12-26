module Api
  module V1
    class BrandsController < Api::V1::BaseController
      allow_guests only: %i[index show]
      reads_from_replica only: %i[index show]
      before_action :set_brand, only: %i[show update destroy]
      before_action -> { authorize!(action_name, @brand || Brand) }, only: %i[create update destroy]

      def index
        pagination = extract_pagination
        result = ::Brands::BrandService.list_brands(pagination: pagination)

        render_success(result, 'Brands retrieved successfully')
      end

      def show
        result = ::Brands::BrandService.find_brand(@brand.id)
        render_success(result, 'Brand retrieved successfully')
      end

      def create
        validator = BrandValidator.for(nil, brand_params)

        unless validator.valid?
          return render_error('Validation failed', :unprocessable_content, validator.errors.full_messages)
        end

        result = ::Brands::BrandService.create_brand(brand_params)

        if result[:success]
          render_success(result[:brand], 'Brand created successfully', :created)
        else
          render_error('Brand could not be created', :unprocessable_content, result[:errors])
        end
      end

      def update
        validator = BrandValidator.for(@brand, brand_params)

        unless validator.valid?
          return render_error('Validation failed', :unprocessable_content, validator.errors.full_messages)
        end

        result = ::Brands::BrandService.update_brand(@brand.id, brand_params)

        if result[:success]
          render_success(result[:brand], 'Brand updated successfully')
        else
          render_error('Brand could not be updated', :unprocessable_content, result[:errors])
        end
      end

      def destroy
        result = ::Brands::BrandService.delete_brand(@brand.id)
        return render_success(nil, 'Brand deleted successfully') if result[:success]

        render_error('Brand could not be deleted', :unprocessable_content, result[:errors])
      end

      private

      def set_brand
        @brand = Brand.lookup(params[:id])
        render_error('Brand not found', :not_found) unless @brand
      end

      def brand_params
        params.expect(brand: %i[name description slug meta_title meta_description])
      end
    end
  end
end
