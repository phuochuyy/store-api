module Brands
  class BrandService
    extend Common::Pagination

    class << self
      def list_brands(pagination: {})
        brands = Brand.with_products_count.order(:name)
        brands = paginate(brands, **pagination)

        {
          brands: brands.map { |brand| BrandSerializer.new(brand).as_json },
          pagination: pagination_meta(brands)
        }
      end

      def find_brand(id)
        brand = Brand.with_products_count.find(id)
        {
          brand: BrandSerializer.new(brand).as_json,
          products_count: brand.products_count
        }
      end

      def create_brand(params)
        brand = Brand.new(params)

        if brand.save
          { success: true, brand: BrandSerializer.new(brand).as_json }
        else
          { success: false, errors: brand.errors.full_messages }
        end
      end

      def update_brand(id, params)
        brand = Brand.find(id)

        if brand.update(params)
          { success: true, brand: BrandSerializer.new(brand).as_json }
        else
          { success: false, errors: brand.errors.full_messages }
        end
      end

      def delete_brand(id)
        brand = Brand.find(id)
        brand.destroy ? { success: true } : { success: false, errors: brand.errors.full_messages }
      end
    end
  end
end
