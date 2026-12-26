module Search
  # What someone typing in the search box may be looking for: names with a word that starts with the text, or, when
  # there are none, names close to it ("iphnoe").
  #
  # Always SQL, also when Elasticsearch does the search: it is fast with the trigram index, never behind, and
  # covers brands and categories, which have no index of their own there.
  class Suggestions
    LIMITS = { products: 5, brands: 3, categories: 3 }.freeze
    LENGTH = (2..50)
    CLOSE = 0.4 # of 1, by word_similarity: a swapped or missing letter passes

    class << self
      def for(text)
        text = clean(text)
        return LIMITS.transform_values { [] } if text.length < LENGTH.min

        found = starting_with(text)
        found.values.all?(&:empty?) ? close_to(text) : found
      end

      private

      def clean(text)
        text.to_s.scrub('').delete("\0").unicode_normalize(:nfc).squish.sub(/\A[^[:alnum:]]+/, '').first(LENGTH.max)
      end

      # Names that start with the text come before those with a later word that does.
      def starting_with(text)
        literal = text.gsub(/[^[:alnum:]\s]/) { |character| "\\#{character}" }

        collect do |records, name|
          records.where(name.matches_regexp("\\m#{literal}", false))
                 .order(name.matches_regexp("^#{literal}", false).desc, name)
        end
      end

      def close_to(text)
        text = Arel::Nodes.build_quoted(text)

        Product.transaction do
          Product.with_connection do |connection|
            connection.execute("SET LOCAL pg_trgm.word_similarity_threshold = #{CLOSE}") # for <%
          end
          collect do |records, name|
            records.where(Arel::Nodes::InfixOperation.new('<%', text, name))
                   .order(Arel::Nodes::NamedFunction.new('word_similarity', [text, name]).desc, name)
          end
        end
      end

      # Only what leads somewhere: active products, and brands and categories that have some.
      def collect(&)
        products = yield(Product.active.with_attached_image, Product.arel_table[:name]).limit(LIMITS[:products])

        {
          products: products.map { |product| ProductSerializer.new(product).as_ref },
          brands: with_products(Brand, LIMITS[:brands], &),
          categories: with_products(Category, LIMITS[:categories], &)
        }
      end

      def with_products(model, limit)
        records = yield(model.with_products_count, model.arel_table[:name])
        records.select { |record| record.products_count.positive? }.first(limit)
               .map { |record| { id: record.id, name: record.name, slug: record.slug } }
      end
    end
  end
end
