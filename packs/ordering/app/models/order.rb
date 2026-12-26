# == Schema Information
#
# Table name: orders
#
#  id             :integer          not null, primary key
#  customer_name  :string(255)
#  customer_email :string(255)
#  customer_phone :string(255)
#  total_amount   :decimal(10, 2)
#  status         :string(255)
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#

class Order < ApplicationRecord
  include RecordsOrderHistory

  ORDER_EVENTS = {
    'pending' => 'order_placed', 'confirmed' => 'order_confirmed', 'shipped' => 'order_shipped',
    'delivered' => 'order_delivered', 'cancelled' => 'order_cancelled'
  }.freeze

  belongs_to :user, optional: true
  belongs_to :cart, optional: true
  belongs_to :discount, optional: true
  belongs_to :shipping_method, optional: true
  belongs_to :tax_rate, optional: true
  has_one :invoice, dependent: :restrict_with_error # first, so that nothing else is deleted
  has_many :order_items, dependent: :destroy
  has_many :products, through: :order_items
  has_many :payments, dependent: :destroy
  has_many :coupons, dependent: :nullify
  has_many :return_requests, dependent: :destroy
  has_many :events, class_name: 'OrderEvent', dependent: :delete_all

  validates :customer_name, presence: true
  validates :customer_email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :customer_phone, presence: true
  validates :total_amount, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :status, presence: true, inclusion: { in: %w[pending confirmed shipped delivered cancelled] }

  # Validate discount consistency
  validate :discount_code_matches_discount_id, if: -> { discount_id.present? && discount_code.present? }

  # Fulfillment and payment are tracked separately: an order can be paid before or after it is
  # confirmed or shipped (cash on delivery), and a refund does not erase how far it got.
  # status only changes through the confirm/ship/deliver/cancel services; payment_status only
  # through Payment (see Payment#sync_order_payment_status).
  enum :status, {
    pending: 'pending',
    confirmed: 'confirmed',
    shipped: 'shipped',
    delivered: 'delivered',
    cancelled: 'cancelled'
  }, default: :pending

  enum :payment_status, {
    unpaid: 'unpaid',
    paid: 'paid',
    payment_failed: 'payment_failed',
    refunded: 'refunded',
    partially_refunded: 'partially_refunded'
  }, default: :unpaid

  scope :recent, -> { order(created_at: :desc) }

  # Orders the customer has left unpaid since the given time: placed before it, with no payment started after
  # it. Not the ones an admin has confirmed or that cost nothing, nor those with cash on delivery or a bank
  # transfer to come. An order an admin took by hand (without a cart) waits until its customer tries to pay online.
  scope :unpaid_since, lambda { |time|
    online = Payment.where(payment_method: PaymentMethod.online)
    offline = Payment.where(payment_method: PaymentMethod.offline)

    where(status: 'pending', payment_status: %w[unpaid payment_failed], created_at: ..time)
      .where('orders.total_amount > 0')
      .where.not(id: Payment.where(created_at: time..).select(:order_id))
      .where.not(id: offline.where(status: 'pending').select(:order_id))
      .and(where.not(cart_id: nil).or(where(id: online.select(:order_id))))
  }

  # Default ordering
  default_scope -> { order(created_at: :desc) }

  def update_total_amount
    subtotal = order_items.sum(&:total_price)
    discount = discount_amount || 0
    shipping = shipping_cost || 0
    tax = tax_amount || 0
    final_total = subtotal - discount + shipping + tax
    update!(
      total_amount: final_total,
      discount_amount: discount,
      shipping_cost: shipping,
      tax_amount: tax
    )
  end

  def subtotal_amount
    order_items.sum(&:total_price)
  end

  def final_amount
    subtotal_amount - (discount_amount || 0) + (shipping_cost || 0) + (tax_amount || 0)
  end

  def discount?
    discount_amount.present? && discount_amount.positive?
  end

  # Order status validation methods (public)
  def can_be_confirmed?
    pending?
  end

  def can_be_cancelled?
    %w[pending confirmed shipped].include?(status)
  end

  def can_be_shipped?
    status == 'confirmed'
  end

  def can_be_delivered?
    status == 'shipped'
  end

  # Shipping and delivery methods (public)
  def shipping_status
    return 'delivered' if delivered?
    return 'in_transit' if shipped?

    'not_shipped'
  end

  def tracking_info?
    tracking_number.present? || carrier.present?
  end

  def tracking_info
    {
      tracking_number: tracking_number,
      carrier: carrier,
      shipped_at: shipped_at
    }
  end

  def delivery_info
    {
      delivered_at: delivered_at,
      delivery_notes: delivery_notes,
      delivery_signature: delivery_signature
    }
  end

  def estimated_delivery_date
    return nil unless shipped_at

    # Simple estimation: 3-5 business days after shipping
    shipped_at + 4.days
  end

  def delivered?
    status == 'delivered'
  end

  def can_be_returned?
    # Order can be returned if delivered and within return period (typically 30 days)
    return false unless delivered?
    return false if delivered_at.nil?

    return_period = 30.days
    delivered_at + return_period >= Time.current
  end

  # Discount (called from OrdersController)
  DISCOUNT_LOCKED_ERROR =
    'Discounts can only change while the order is pending and unpaid, with no payment under way'.freeze

  ITEMS_LOCKED_ERROR = 'Items can only change while the order is pending and unpaid, with no payment under way'.freeze

  # Discounts, promotions and items all change what the customer owes, so they can only change
  # while the order is still being placed: pending, and not paid yet (or after a failed payment).
  # The amount of an online payment is fixed once it has started, so the customer could pay the old total.
  def amount_editable?
    pending? && (unpaid? || payment_failed?) && payments.open_online.none?
  end

  def apply_discount(discount_code)
    return { success: false, error: DISCOUNT_LOCKED_ERROR } unless amount_editable?

    redeemable = Discounts::RedeemableCode.find(discount_code, user: user, order: self)
    refusal = discount_refusal(redeemable&.discount)
    return { success: false, error: refusal } if refusal

    calculated_discount = redeemable.discount.amount_off(subtotal_amount)
    return { success: false, error: 'No discount applicable' } if calculated_discount <= 0

    error = switch_discount_to(redeemable, calculated_discount)
    return { success: false, error: error } if error

    { success: true, discount_amount: calculated_discount, discount: redeemable.discount }
  end

  # Gives back what the order's discount code took: one use of the discount, and the coupon if it was one.
  def release_discount_use!
    discount&.release_usage!
    coupons.used.each(&:release!)
  end

  def remove_discount
    removed = with_lock do
      next false unless amount_editable?

      release_discount_use!
      update!(discount: nil, discount_code: nil, discount_amount: 0)
      update_total_amount
      true
    end
    removed ? { success: true } : { success: false, error: DISCOUNT_LOCKED_ERROR }
  end

  def total_items
    order_items.sum(:quantity)
  end

  # Payment-related methods
  def latest_payment
    payments.recent.first
  end

  def successful_payments
    payments.successful
  end

  def total_paid_amount
    successful_payments.sum(:amount)
  end

  # @return [Array<String>] Empty for an order taken by hand, which has no address
  def shipping_address_lines
    address = shipping_address_snapshot || {}
    [
      address['full_name'], address['address_line1'], address['address_line2'],
      address.values_at('city', 'state', 'postal_code').compact_blank.join(', '), address['country']
    ].compact_blank
  end

  # @return [String] An amount in the currency of the order, such as "1,234.50 USD"
  def money(amount)
    ActiveSupport::NumberHelper.number_to_currency(amount, format: "%n #{currency}")
  end

  # Any order that is not cancelled can be paid until a payment succeeds, whatever its
  # fulfillment status (cash on delivery is paid after shipping).
  def can_be_paid?
    !cancelled? && (unpaid? || payment_failed?)
  end

  def can_be_refunded?
    paid? && successful_payments.any?
  end

  def payment_methods_used
    payments.joins(:payment_method).pluck('payment_methods.name').uniq
  end

  def cancelled?
    status == 'cancelled'
  end

  def shipped?
    status == 'shipped'
  end

  private

  def order_of_history
    self
  end

  def order_event_details
    case status
    when 'shipped' then { tracking_number: tracking_number, carrier: carrier }
    when 'cancelled' then { reason: cancellation_reason }
    else {}
    end
  end

  # Why the code cannot be used on this order, or nil.
  def discount_refusal(discount)
    return 'Invalid discount code' unless discount
    return 'Discount does not meet minimum amount requirement' unless discount.meets_minimum_amount?(subtotal_amount)

    'Discount does not apply to items in this order' unless discount.applies_to_items?(order_items)
  end

  # Runs under the order's row lock, so two requests on the same order cannot both take a use.
  # An order holds one code: applying the same one again takes nothing, and switching gives the
  # previous one back. If the new code has no use left, the rollback keeps the previous one.
  # Returns an error message, or nil.
  def switch_discount_to(redeemable, amount)
    error = Discounts::RedeemableCode::LIMIT_REACHED
    with_lock(requires_new: true) do
      next error = DISCOUNT_LOCKED_ERROR unless amount_editable?

      unless discount_id == redeemable.discount.id && discount_code == redeemable.code
        release_discount_use!
        raise ActiveRecord::Rollback unless redeemable.claim!(self)
      end

      update!(discount: redeemable.discount, discount_code: redeemable.code, discount_amount: amount)
      update_total_amount
      error = nil
    end
    error
  end

  # discount_code is the discount's own code or one of its coupons'.
  def discount_code_matches_discount_id
    code = discount_code.upcase
    discount = Discount.find_by(id: discount_id)
    if discount.nil?
      errors.add(:discount_id, 'does not exist')
    elsif discount.code != code && !discount.coupons.exists?(code: code)
      errors.add(:discount_code, 'does not match the selected discount')
    end
  end
end
