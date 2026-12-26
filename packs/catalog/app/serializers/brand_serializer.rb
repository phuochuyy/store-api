class BrandSerializer
  def initialize(brand)
    @brand = brand
  end

  def as_json
    {
      id: @brand.id,
      name: @brand.name,
      slug: @brand.slug,
      description: @brand.description,
      meta_title: @brand.meta_title,
      meta_description: @brand.meta_description,
      logo_url: logo_url,
      products_count: @brand.products_count,
      created_at: @brand.created_at&.iso8601,
      updated_at: @brand.updated_at&.iso8601
    }
  end

  private

  def logo_url
    @brand.read_attribute(:logo_url)
  end
end
