module Products
  class ProductService
    # Relevance boosts for Elasticsearch: a hit in the name outranks a hit in the description.
    ELASTICSEARCH_FIELDS = %w[name^5 brand_name^3 category_name^2 description].freeze
    # Raised when the cluster is down, slow or rejects the request.
    ELASTICSEARCH_ERRORS = [Searchkick::Error, Elastic::Transport::Transport::Error, Faraday::Error].freeze

    extend Common::Pagination

    # viewer is the signed-in user, or nil for a guest: only admins see drafts and archived products.
    class << self
      def list_products(filters: {}, pagination: {}, viewer: nil)
        products = visible_to(viewer)
        products = apply_filters(products, filters)
        products = paginate(products, **pagination)

        {
          products: products.map { |product| ProductSerializer.new(product).as_json },
          pagination: pagination_meta(products)
        }
      end

      def find_product(id, viewer: nil)
        product = visible_to(viewer).find(id)
        {
          product: ProductSerializer.new(product).as_json,
          related_products: get_related_products(product, viewer)
        }
      end

      # Admins search with SQL: the Elasticsearch index only holds active products.
      def search_products(filters: {}, pagination: {}, viewer: nil, facets: false)
        in_index = Search::Backend.elasticsearch? && !viewer&.admin?
        from_index = search_with_elasticsearch(filters, pagination, facets) if in_index
        products = from_index || paginate(apply_search_filters(visible_to(viewer), filters), **pagination)

        result = {
          products: products.map { |product| ProductSerializer.new(product).as_json },
          pagination: pagination_meta(products),
          search_query: filters[:search]
        }
        result[:facets] = facets_of(from_index, filters, viewer) if facets
        result
      end

      def create_product(params)
        product = Product.new(params)

        if product.save
          { success: true, product: ProductSerializer.new(product).as_json }
        else
          { success: false, error: product.errors.full_messages.join(', ') }
        end
      end

      def update_product(id, params, by:)
        product = Product.find(id)
        result = UpdateService.call(product, params, by: by)
        return { **result, error: result[:errors].join(', ') } unless result[:success]

        { success: true, product: ProductSerializer.new(product).as_json }
      end

      def delete_product(id)
        product = Product.find(id)
        return { success: true } if product.destroy

        { success: false, error: 'Cannot delete product with existing order items' }
      end

      private

      def visible_to(viewer)
        ProductPolicy::Scope.new(viewer, Product).resolve.with_listing_associations
      end

      def facets_of(from_index, filters, viewer)
        return Facets.from_elasticsearch(from_index.aggs) if from_index

        products = ProductPolicy::Scope.new(viewer, Product).resolve
        Facets.from_sql { |*own_filters| apply_search_filters(products, filters.except(*own_filters)) }
      end

      def apply_status_filter(products, status)
        status.blank? ? products : products.where(status: status)
      end

      def apply_filters(products, filters)
        products = apply_search_filter(products, filters[:search])
        products = apply_status_filter(products, filters[:status])
        products = apply_brand_filter(products, filters[:brand_id])
        products = apply_category_filter(products, filters[:category_id])
        products = apply_price_filters(products, filters[:min_price], filters[:max_price])
        apply_stock_filter(products, filters[:in_stock])
      end

      def apply_search_filter(products, search_term)
        return products if search_term.blank?

        products.where(Search::Like.contains(Product.arel_table[:name], search_term))
      end

      def apply_brand_filter(products, brand_id)
        return products if brand_id.blank?

        products.where(brand_id: brand_id)
      end

      def apply_category_filter(products, category_id)
        return products if category_id.blank?

        products.in_category(category_id)
      end

      def apply_price_filters(products, min_price, max_price)
        products = products.where(price: (min_price)..) if min_price.present?
        products = products.where(price: ..(max_price)) if max_price.present?
        products
      end

      def apply_stock_filter(products, in_stock)
        return products unless in_stock_requested?(in_stock)

        products.where('stock_quantity > 0')
      end

      # Query params arrive as strings ("true"), so cast instead of comparing with `true`.
      def in_stock_requested?(value)
        ActiveModel::Type::Boolean.new.cast(value) == true
      end

      def apply_search_filters(products, filters)
        products = apply_full_text_search(products, filters[:search])
        products = apply_status_filter(products, filters[:status])
        products = apply_brand_filter(products, filters[:brand_id])
        products = apply_category_filter(products, filters[:category_id])
        products = apply_price_filters(products, filters[:min_price], filters[:max_price])
        apply_stock_filter(products, filters[:in_stock])
      end

      def apply_full_text_search(products, search_term)
        return products if search_term.blank?

        # Ids instead of joins: PostgreSQL can only combine the indexes of one table.
        text = Search::Like.contains([Product.arel_table[:name], Product.arel_table[:description]], search_term)
        products.where(text)
                .or(products.where(brand_id: Search::Like.ids_named(Brand, search_term)))
                .or(products.where(category_id: Search::Like.ids_named(Category, search_term)))
      end

      # Relevance-ranked, typo-tolerant search with the same filters as the SQL search.
      # Returns nil when Elasticsearch cannot answer, and the caller falls back to SQL: an
      # outage of the search cluster degrades search instead of failing the request.
      def search_with_elasticsearch(filters, pagination, facets)
        where = elasticsearch_where(filters)
        results = Product.search(
          filters[:search].presence || '*',
          fields: ELASTICSEARCH_FIELDS,
          where: where,
          includes: Product::LISTING_INCLUDES,
          scope_results: ->(products) { products.merge(Product.active) }, # the index may lag behind
          **pagination_options(**pagination),
          **(facets ? Facets.elasticsearch_options(where) : {})
        )
        results.to_a # run the query here so connection errors are rescued below
        results
      rescue *ELASTICSEARCH_ERRORS => e
        Rails.logger.warn("[search] Elasticsearch unavailable (#{e.class}: #{e.message}); using SQL search")
        nil
      end

      def elasticsearch_where(filters)
        {
          brand_id: (Array.wrap(filters[:brand_id]).map(&:to_i) if filters[:brand_id].present?),
          category_id: (Category.branch(filters[:category_id]).ids if filters[:category_id].present?),
          price: elasticsearch_price_range(filters),
          in_stock: (true if in_stock_requested?(filters[:in_stock]))
        }.compact
      end

      def elasticsearch_price_range(filters)
        { gte: filters[:min_price].presence&.to_f, lte: filters[:max_price].presence&.to_f }.compact.presence
      end

      def get_related_products(product, viewer)
        visible_to(viewer).where(category: product.category)
                          .where.not(id: product.id)
                          .limit(4)
                          .map { |p| ProductSerializer.new(p).as_json }
      end
    end
  end
end
