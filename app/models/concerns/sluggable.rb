# The address of a product, brand or category in the shop (`/products/iphone-15-pro`), and what search engines
# show for it.
#
# A record gets its slug from its name when it is created. Renaming it keeps the slug, so that links to it still
# work; an admin can choose another one, or clear it to get one from the current name.
module Sluggable
  extend ActiveSupport::Concern

  # At least one letter: a slug never looks like an id.
  SLUG_FORMAT = /\A(?=.*[a-z])[a-z0-9]+(-[a-z0-9]+)*\z/
  SLUG_MAX = 120
  GENERATED_SLUG_MAX = 100 # leaves room for the number that tells equal names apart

  included do
    # Slugs that would be hidden behind a route of their own, such as /products/search.
    class_attribute :reserved_slugs, default: [].freeze, instance_accessor: false

    normalizes :meta_title, :meta_description, with: ->(text) { text.strip.presence }

    before_validation :lock_slugs, if: -> { slug.blank? || will_save_change_to_slug? }
    before_validation :generate_slug, if: -> { slug.blank? }

    validates :slug, uniqueness: true, length: { maximum: SLUG_MAX },
                     format: { with: SLUG_FORMAT, message: :slug_format },
                     exclusion: { in: ->(record) { record.class.reserved_slugs } }
    validates :meta_title, length: { maximum: 70 }
    validates :meta_description, length: { maximum: 160 }
  end

  class_methods do
    # Finds a record by the id or the slug of a URL, or nil. Works on a scope: policy_scope(Product).lookup(key).
    def lookup(key)
      key = key.to_s
      return find_by(id: key) if key.match?(/\A\d+\z/)

      find_by(slug: key) if key.match?(SLUG_FORMAT)
    end
  end

  private

  # Saves that choose a slug take turns until they commit, so two products created with the same name at the same
  # moment get different slugs instead of an error from the unique index.
  def lock_slugs
    self.class.with_connection do |connection|
      connection.execute("SELECT pg_advisory_xact_lock(hashtext('#{self.class.table_name}.slug'))")
    end
  end

  def generate_slug
    base = slug_base
    taken = self.class.unscoped.where.not(id: id).where('slug = :base OR slug LIKE :numbered',
                                                        base: base, numbered: "#{base}-%").pluck(:slug)
    taken += self.class.reserved_slugs

    self.slug = base
    number = 1
    self.slug = "#{base}-#{number += 1}" while taken.include?(slug)
  end

  # parameterize drops the letters it does not know, Vietnamese ones among them, so accents go first. A name with
  # no Latin letter gets the name of the model: "product", "product-2024".
  def slug_base
    base = name.to_s.unicode_normalize(:nfd).gsub(/\p{Mn}/, '').tr('đĐ', 'dD').parameterize
    base = base.tr('_', '-').squeeze('-').first(GENERATED_SLUG_MAX).gsub(/\A-|-\z/, '')
    base.match?(/[a-z]/) ? base : [model_name.singular, base.presence].compact.join('-')
  end
end
