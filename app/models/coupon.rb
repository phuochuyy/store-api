# A single-use code for a discount. Customers use it like the discount's own code (see
# Discounts::RedeemableCode); it also counts as one use of the discount.
class Coupon < ApplicationRecord
  # Associations
  belongs_to :discount
  belongs_to :user, optional: true
  belongs_to :order, optional: true

  # Validations
  validates :code, presence: true, uniqueness: true
  validates :status, inclusion: { in: %w[active used expired cancelled] }
  validates :discount_amount, numericality: { greater_than_or_equal_to: 0 }

  scope :active, -> { where(status: 'active') }
  scope :used, -> { where(status: 'used') }
  scope :expired, -> { where(status: 'expired') }
  scope :cancelled, -> { where(status: 'cancelled') }
  scope :available, -> { active.where(used_at: nil) }
  # A coupon without a user works for anyone.
  scope :usable_by, ->(user) { where(user_id: [nil, user&.id].uniq) }

  before_validation :generate_code, on: :create
  before_validation :normalize_code
  before_save :set_used_at_if_used

  # Instance methods
  def used?
    status == 'used' || used_at.present?
  end

  # One conditional UPDATE, so two orders cannot both take the coupon. Returns whether this one did.
  def redeem!(order)
    now = Time.current
    # rubocop:disable-next Rails/SkipsModelValidations
    taken = self.class.available.where(id: id)
                .update_all(status: 'used', used_at: now, order_id: order.id, updated_at: now) == 1
    reload
    taken
  end

  # Gives the coupon back when its order drops the code or is cancelled.
  def release!
    update!(status: 'active', used_at: nil, order: nil)
  end

  def cancel!
    return { success: false, error: 'Cannot cancel used coupon' } if used?

    update!(status: 'cancelled')
    { success: true }
  end

  def expire!
    update!(status: 'expired')
  end

  private

  def generate_code
    self.code ||= generate_unique_code
  end

  def generate_unique_code
    loop do
      code = "COUPON#{SecureRandom.hex(6).upcase}"
      break code unless Coupon.exists?(code: code)
    end
  end

  def normalize_code
    self.code = code&.upcase&.strip
  end

  def set_used_at_if_used
    self.used_at = Time.current if status == 'used' && used_at.nil?
  end
end
