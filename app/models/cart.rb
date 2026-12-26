# == Schema Information
#
# Table name: carts
#
#  id           :integer          not null, primary key
#  user_id      :integer
#  session_id   :string(255)      not null
#  status       :string(255)      default("active")
#  total_amount :decimal(10, 2)   default(0.0)
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#  reminded_at  :datetime
#

class Cart < ApplicationRecord
  belongs_to :user, optional: true
  has_many :cart_items, dependent: :destroy
  has_many :products, through: :cart_items

  validates :session_id, presence: true
  validates :status, presence: true, inclusion: { in: %w[active abandoned completed] }
  validates :total_amount, numericality: { greater_than_or_equal_to: 0 }

  enum :status, {
    active: 'active',
    abandoned: 'abandoned',
    completed: 'completed'
  }

  scope :active, -> { where(status: 'active') }
  scope :for_user, ->(user) { where(user: user) }
  scope :for_session, ->(session_id) { where(session_id: session_id) }

  # Carts of signed-in customers whose last change, to the cart or one of its items, was in that period.
  # Changing an item touches the cart only when the total changes.
  scope :left_during, lambda { |period|
    active.where.not(user_id: nil).joins(:cart_items).group(:id)
          .having('GREATEST(carts.updated_at, MAX(cart_items.updated_at)) BETWEEN ? AND ?', period.begin, period.end)
  }

  def total_items
    cart_items.sum(:quantity)
  end

  # Summed in SQL: a loaded cart_items association goes stale when a line is saved through another object.
  def calculate_total_amount
    total = cart_items.sum('quantity * unit_price')
    update!(total_amount: total)
    total
  end

  # One line per product and variant: the same product in another variant gets its own line.
  def add_product(product, quantity = 1, variant: nil)
    attempts = 0
    begin
      cart_item = item_for(product, variant)

      if cart_item
        cart_item.increment(:quantity, quantity)
        cart_item.save!
      else
        create_line!(product, variant, quantity)
      end
    rescue ActiveRecord::RecordNotUnique
      # A concurrent request created the same line first; add to it instead.
      attempts += 1
      retry if attempts == 1
      raise
    end

    calculate_total_amount
  end

  def item_for(product, variant = nil)
    cart_items.find_by(product: product, product_variant: variant)
  end

  def clear
    cart_items.destroy_all
    update!(total_amount: 0.0)
  end

  delegate :empty?, to: :cart_items

  def self.find_or_create_for_user(user)
    find_or_create_by(user: user, status: 'active') do |cart|
      cart.session_id = SecureRandom.uuid
    end
  end

  def self.find_or_create_for_session(session_id)
    find_or_create_by(session_id: session_id, status: 'active') do |cart|
      cart.session_id = session_id
    end
  end

  private

  # A savepoint, so a duplicate insert leaves a caller's transaction usable for the retry.
  def create_line!(product, variant, quantity)
    transaction(requires_new: true) do
      cart_items.create!(
        product: product,
        product_variant: variant,
        quantity: quantity,
        unit_price: variant ? variant.price : product.price
      )
    end
  end
end
