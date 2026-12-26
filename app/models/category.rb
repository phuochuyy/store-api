# == Schema Information
#
# Table name: categories
#
#  id          :integer          not null, primary key
#  name        :string(255)
#  description :text(65535)
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#

# Categories form a tree of up to MAX_DEPTH levels. Whatever is said of a category holds for those below it: its
# products, discounts, promotions and tax rates.
class Category < ApplicationRecord
  include ReindexesProductsOnRename
  include ProductsCount
  include Sluggable

  MAX_DEPTH = 3

  self.reserved_slugs = %w[tree].freeze # the routes under /categories

  belongs_to :parent, class_name: 'Category', optional: true
  has_many :children, class_name: 'Category', foreign_key: :parent_id, inverse_of: :parent,
                      dependent: :restrict_with_error
  has_many :products, dependent: :restrict_with_error
  has_many :tax_rates, dependent: :restrict_with_error

  # Two moves at the same moment could each be fine and form a loop together.
  before_validation -> { self.class.take_turn(:parent) }, if: :new_parent?

  validates :name, presence: true, uniqueness: true, length: { minimum: 2, maximum: 50 }
  validates :description, presence: true, length: { minimum: 10, maximum: 500 }
  validate :fits_under_parent, if: :new_parent?

  scope :with_products, -> { joins(:products).distinct }

  # The categories with these ids and all those below them.
  scope :branch, lambda { |ids|
    roots = unscoped.where(id: ids).select(:id)
    below = unscoped.joins('JOIN branch ON categories.parent_id = branch.id').select(:id)
    where(id: unscoped.with_recursive(branch: [roots, below]).from('branch').select('branch.id'))
  }

  class << self
    # The ids of a category and of those above it, nearest first.
    def path_ids(id)
      return [] unless id

      connection_pool.with_connection do |connection|
        connection.select_values(sanitize_sql([<<~SQL.squish, { id: id, max: MAX_DEPTH }]))
          WITH RECURSIVE path AS (
            SELECT id, parent_id, 1 AS level FROM categories WHERE id = :id
            UNION ALL
            SELECT above.id, above.parent_id, path.level + 1
            FROM categories above JOIN path ON above.id = path.parent_id WHERE path.level < :max
          ) SELECT id FROM path ORDER BY level
        SQL
      end
    end

    # The same as `branch`, for each row of a list of categories.
    def counted_products
      <<~SQL.squish
        products.category_id IN (
          WITH RECURSIVE branch(id) AS (
            SELECT categories.id
            UNION ALL
            SELECT below.id FROM categories below JOIN branch ON below.parent_id = branch.id
          ) SELECT id FROM branch
        )
      SQL
    end
  end

  # From the top of the tree down to the parent.
  def ancestors
    self.class.find(self.class.path_ids(parent_id)).reverse
  end

  def active_products
    Product.active.in_category(id)
  end

  private

  def new_parent?
    parent_id.present? && will_save_change_to_parent_id?
  end

  def fits_under_parent
    path = self.class.path_ids(parent_id)

    if path.empty?
      errors.add(:parent_id, :required)
    elsif path.include?(id)
      errors.add(:parent_id, :category_loop)
    elsif path.size + levels > MAX_DEPTH
      errors.add(:parent_id, :category_depth, count: MAX_DEPTH)
    end
  end

  # How many levels of the tree this category and those below it take.
  def levels
    return 1 if new_record? || children.reload.empty?

    self.class.exists?(parent_id: children.map(&:id)) ? 3 : 2
  end
end
