# frozen_string_literal: true

# == Schema Information
#
# Table name: payments
#
#  id               :integer          not null, primary key
#  order_id         :integer          not null
#  payment_method_id :integer          not null
#  amount           :decimal(10, 2)   not null
#  status           :string           default("pending"), not null
#  transaction_id   :string
#  gateway_response :text
#  processed_at     :datetime
#  failure_reason   :string
#  metadata         :json
#  currency         :string           default("USD"), not null
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#

class Payment < ApplicationRecord
  include RecordsOrderHistory

  # Money that goes back is recorded by its Refund.
  ORDER_EVENTS = {
    'pending' => 'payment_started', 'completed' => 'payment_completed', 'failed' => 'payment_failed',
    'cancelled' => 'payment_cancelled'
  }.freeze

  # Associations
  belongs_to :order
  belongs_to :payment_method
  delegate :offline?, to: :payment_method
  has_one :invoice, dependent: :restrict_with_error
  has_many :refunds, dependent: :destroy

  # Validations
  validates :amount, presence: true, numericality: { greater_than: 0 }
  validates :status, presence: true
  validates :currency, presence: true
  validates :transaction_id, uniqueness: true, allow_nil: true

  enum :status, {
    pending: 'pending',
    processing: 'processing',
    completed: 'completed',
    failed: 'failed',
    cancelled: 'cancelled',
    refunded: 'refunded',
    partially_refunded: 'partially_refunded'
  }

  scope :recent, -> { order(created_at: :desc) }
  scope :successful, -> { where(status: 'completed') }
  scope :failed, -> { where(status: %w[failed cancelled]) }
  # The customer's money arrived, and not all of it went back.
  scope :collected, -> { where(status: %w[completed partially_refunded]) }
  # Online payments the customer may still be able to pay. After a decline Stripe accepts another card
  # for the same payment, so a failed one stays open once the gateway knows it.
  scope :open_online, lambda {
    where(status: %w[pending processing]).or(where(status: 'failed').where.not(transaction_id: nil))
                                         .where(payment_method: PaymentMethod.online)
  }
  scope :by_status, ->(status) { where(status: status) }
  scope :by_payment_method, ->(method) { where(payment_method: method) }

  before_validation :set_defaults
  after_update :sync_order_payment_status, if: :saved_change_to_status?

  # Methods
  def processing_fee
    payment_method.calculate_processing_fee(amount)
  end

  def total_amount
    amount + processing_fee
  end

  def successful?
    completed?
  end

  def failed?
    %w[failed cancelled].include?(status)
  end

  # See the scope open_online.
  def open?
    !offline? && (pending? || processing? || (status == 'failed' && transaction_id.present?))
  end

  # Sums over the loaded association, so a list of payments can preload it.
  def refunded_amount
    refunds.select(&:succeeded?).sum(BigDecimal(0), &:amount)
  end

  # Pending refunds count as spent: the gateway may have paid them already.
  def refundable_amount
    return BigDecimal(0) unless completed? || partially_refunded?

    amount - refunds.reject(&:failed?).sum(BigDecimal(0), &:amount)
  end

  # Through the gateway. Offline payments are refunded by hand (Payments::OfflinePaymentService).
  def can_be_refunded?
    payment_method.supports_refunds? && refundable_amount.positive?
  end

  # Follows the refunds that went through; the caller holds the order's lock.
  def update_refund_status!
    refunds.reset
    update!(status: status_after_refunds)
  end

  def mark_as_processing!
    update!(status: 'processing')
  end

  def mark_as_completed!(transaction_id: nil, gateway_response: nil)
    update!(
      status: 'completed',
      transaction_id: transaction_id,
      gateway_response: gateway_response,
      processed_at: Time.current
    )
  end

  def mark_as_failed!(reason: nil, gateway_response: nil)
    update!(
      status: 'failed',
      failure_reason: reason,
      gateway_response: gateway_response,
      processed_at: Time.current
    )
  end

  def mark_as_cancelled!(reason: nil)
    update!(
      status: 'cancelled',
      failure_reason: reason,
      processed_at: Time.current
    )
  end

  def processing_time
    return nil unless processed_at

    processed_at - created_at
  end

  def gateway_data
    return {} if gateway_response.blank?

    JSON.parse(gateway_response)
  rescue JSON::ParserError
    {}
  end

  def metadata_data
    metadata || {}
  end

  private

  # A payment is completed again when its refund fails after all: no new money came in.
  def order_event(from)
    super unless %w[refunded partially_refunded].include?(from)
  end

  def order_event_details
    { payment_id: id, amount: amount, currency: currency, payment_method: payment_method.name }
  end

  # Back to completed when the only refund failed after all.
  def status_after_refunds
    return 'completed' if refunded_amount.zero?

    refunded_amount >= amount ? 'refunded' : 'partially_refunded'
  end

  def set_defaults
    self.currency ||= 'USD'
    self.status ||= 'pending'
  end

  # Keeps Order#payment_status in step with this payment. It never touches the order's
  # fulfillment status: paying or refunding does not move an order along or back.
  def sync_order_payment_status
    new_order_payment_status = order_payment_status_after_change
    if new_order_payment_status
      newly_paid = new_order_payment_status == 'paid' && order.can_be_paid?
      order.update!(payment_status: new_order_payment_status)
      if newly_paid
        Invoices::InvoiceService.issue(order, self)
        Orders::Events.publish('order_paid', order)
      end
    end
    return unless completed?

    order.payments.pending.joins(:payment_method)
         .where(payment_methods: { gateway_type: PaymentMethod::OFFLINE_GATEWAY_TYPES }).find_each do |other|
      other.mark_as_cancelled!(reason: 'Order paid by another payment')
    end
  end

  # The order payment status this payment's new status leads to, or nil to leave it as is. A
  # cancelled payment was withdrawn rather than declined (for instance when its order is
  # cancelled), so it leaves the order's payment status alone. So does the refund of a payment the
  # order did not need, because another one paid for it.
  def order_payment_status_after_change
    case status
    when 'completed' then 'paid'
    when 'failed' then 'payment_failed' if order.unpaid?
    when 'refunded', 'partially_refunded' then status unless order.payments.collected.where.not(id: id).exists?
    end
  end
end
