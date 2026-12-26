module Products
  # What the filters next to a search offer: the brands, categories and prices of what was found, with counts.
  #
  # Each facet leaves its own filter out. With a brand chosen, the brands still show what choosing another one
  # would find, while the categories and prices only count that brand.
  class Facets
    # Where each price range but the first starts.
    PRICE_STEPS = [100, 250, 500, 1000].freeze

    class << self
      # The block returns the products that match every filter except the ones it is given.
      def from_sql
        build(
          brands: yield(:brand_id).group(:brand_id).count,
          categories: yield(:category_id).group(:category_id).count,
          price: sql_prices(yield(:min_price, :max_price)),
          in_stock: yield(:in_stock).available.count
        )
      end

      # The aggregations to ask Elasticsearch for, along with a search that has these conditions.
      def elasticsearch_options(where)
        priced = where.except(:price)
        starts = [nil, *PRICE_STEPS]
        ranges = starts.zip(PRICE_STEPS).map { |from, to| { from: from, to: to }.compact } # `to` is not included

        {
          smart_aggs: false, # it cannot leave the price out of price_min and price_max
          aggs: {
            brand_id: { where: where.except(:brand_id) },
            category_id: { where: where.except(:category_id) },
            in_stock: { where: where.except(:in_stock) },
            price: { where: priced, ranges: ranges },
            price_min: { where: priced, min: { field: :price } },
            price_max: { where: priced, max: { field: :price } }
          }
        }
      end

      def from_elasticsearch(aggs)
        counts = ->(name) { aggs[name]['buckets'].to_h { |bucket| [bucket['key'], bucket['doc_count']] } }

        build(
          brands: counts.call('brand_id'),
          categories: counts.call('category_id'),
          price: elasticsearch_prices(aggs),
          in_stock: counts.call('in_stock').fetch(1, 0) # true is 1 there
        )
      end

      private

      def sql_prices(products)
        price = Product.arel_table[:price]
        min, max = products.pick(price.minimum, price.maximum)
        range = Arel.sql("width_bucket(products.price, ARRAY[#{PRICE_STEPS.join(',')}]::numeric[])")

        { min: min, max: max, ranges: ranges(products.group(range).count) }
      end

      def elasticsearch_prices(aggs)
        min, max = %w[price_min price_max].map { |name| aggs[name]['value']&.to_d&.round(2) }
        counts = aggs['price']['buckets'].pluck('doc_count').each_with_index.to_h { |count, i| [i, count] }

        { min: min, max: max, ranges: ranges(counts) }
      end

      def build(brands:, categories:, price:, in_stock:)
        {
          brands: options(Brand.where(id: brands.keys), brands),
          categories: category_options(categories),
          price: price,
          in_stock: in_stock
        }
      end

      # The most common first.
      def options(records, counts)
        options = records.map do |record|
          { id: record.id, name: record.name, slug: record.slug, count: counts.fetch(record.id) }
        end
        options.sort_by { |option| [-option[:count], option[:name]] }
      end

      # A product counts for its category and for those above it, as in the category_id filter.
      def category_options(counts)
        categories = Category.select(:id, :parent_id, :name, :slug).index_by(&:id)
        totals = Hash.new(0)
        counts.each do |id, count|
          while id
            totals[id] += count
            id = categories[id]&.parent_id
          end
        end

        found = categories.values_at(*totals.keys).compact
        options(found, totals).map { |option| option.merge(parent_id: categories[option[:id]].parent_id) }
      end

      # counts can leave out the ranges with no product. The limits can be sent back as the min_price and max_price
      # filters, which include both.
      def ranges(counts)
        starts = [0, *PRICE_STEPS]
        starts.each_with_index.map do |start, i|
          { min_price: start.to_d, max_price: starts[i + 1]&.then { |following| following - 0.01.to_d },
            count: counts.fetch(i, 0) }
        end
      end
    end
  end
end
