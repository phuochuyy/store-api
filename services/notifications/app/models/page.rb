# One page of a list, numbered as in the store.
class Page
  def initialize(records, number:, size:)
    @all = records
    @number = [number.to_i, 1].max
    @size = size.to_i.positive? ? [size.to_i, 100].min : 20
  end

  def records
    @all.limit(@size).offset((@number - 1) * @size)
  end

  def about
    total = @all.count
    pages = total.fdiv(@size).ceil
    { current_page: @number, total_pages: pages, total_count: total, per_page: @size,
      has_next_page: @number < pages, has_prev_page: @number > 1 }
  end
end
