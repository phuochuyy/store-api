# The products, brands and categories there are get the slug Sluggable would give them. The rules are repeated
# here, so that this migration still runs when the model changes.
class AddSlugsAndSeoFields < ActiveRecord::Migration[8.1]
  TABLES = %i[products brands categories].freeze
  PRODUCT_ROUTES = %w[search reviews wishlists comparisons].freeze

  def up
    TABLES.each do |table|
      add_column table, :slug, :string
      add_column table, :meta_title, :string
      add_column table, :meta_description, :string
      fill_slugs(table)
      change_column_null table, :slug, false
      add_index table, :slug, unique: true
    end
  end

  def down
    TABLES.each { |table| remove_columns table, :slug, :meta_title, :meta_description }
  end

  private

  def fill_slugs(table)
    taken = table == :products ? PRODUCT_ROUTES.to_set : Set.new

    select_rows("SELECT id, name FROM #{table} ORDER BY id").each do |id, name|
      base = slug_base(name, table.to_s.singularize)
      slug = base
      number = 1
      slug = "#{base}-#{number += 1}" until taken.add?(slug)
      execute "UPDATE #{table} SET slug = #{quote(slug)} WHERE id = #{id.to_i}"
    end
  end

  def slug_base(name, fallback)
    base = name.to_s.unicode_normalize(:nfd).gsub(/\p{Mn}/, '').tr('đĐ', 'dD').parameterize(separator: '-')
    base = base.tr('_', '-').squeeze('-').first(100).gsub(/\A-|-\z/, '')
    base.match?(/[a-z]/) ? base : [fallback, base.presence].compact.join('-')
  end
end
