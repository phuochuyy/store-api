module Search
  # PostgreSQL case-insensitive substring search. The term is escaped, so a
  # user typing % or _ matches those characters instead of using them as wildcards.
  #
  #   Product.where(Search::Like.contains(Product.arel_table[:name], params[:q]))
  #   Product.where(brand_id: Search::Like.ids_named(Brand, params[:q]))
  module Like
    module_function

    def contains(columns, term)
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(term.to_s)}%"
      # Array.wrap, not Array(): an Arel attribute is a Struct, which Array() would split.
      Array.wrap(columns).map { |column| column.matches(pattern) }.reduce(:or)
    end

    # To search a table and those it belongs to without a join, which would keep PostgreSQL from using the indexes.
    def ids_named(model, term)
      model.where(contains(model.arel_table[:name], term)).ids
    end
  end
end
