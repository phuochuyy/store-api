module Common
  module Pagination
    extend ActiveSupport::Concern

    private

    def paginate(collection, page: nil, per_page: nil)
      options = pagination_options(page: page, per_page: per_page)
      collection.page(options[:page]).per(options[:per_page])
    end

    def pagination_options(page: nil, per_page: nil)
      size = per_page.to_i
      { page: [page.to_i, 1].max, per_page: size.positive? ? [size, 100].min : 10 }
    end

    def pagination_meta(paginated_collection)
      {
        current_page: paginated_collection.current_page,
        total_pages: paginated_collection.total_pages,
        total_count: paginated_collection.total_count,
        per_page: paginated_collection.limit_value,
        has_next_page: paginated_collection.current_page < paginated_collection.total_pages,
        has_prev_page: paginated_collection.current_page > 1
      }
    end

    def extract_pagination
      {
        page: params[:page]&.to_i || 1,
        per_page: params[:per_page]&.to_i || 10
      }
    end
  end
end
