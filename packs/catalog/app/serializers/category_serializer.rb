class CategorySerializer
  def initialize(category)
    @category = category
  end

  def as_json
    {
      id: @category.id,
      parent_id: @category.parent_id,
      name: @category.name,
      slug: @category.slug,
      description: @category.description,
      meta_title: @category.meta_title,
      meta_description: @category.meta_description,
      products_count: @category.products_count,
      created_at: @category.created_at,
      updated_at: @category.updated_at
    }
  end

  # For links to a category.
  def as_ref
    { id: @category.id, name: @category.name, slug: @category.slug }
  end
end
