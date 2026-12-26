require 'rails_helper'

# Orders the customer never paid are cancelled after 30 minutes, which puts their items back in stock.
RSpec.describe ExpireUnpaidOrdersJob do
  include ActiveSupport::Testing::TimeHelpers
  include StripeHelpers
  include PaypalHelpers
  include JobHelper

  let(:customer) { create(:user) }
  let!(:admin) { create(:user, :admin) }
  let(:product) { create(:product, price: 50.00, stock_quantity: 5) }
  let(:stripe) { create(:payment_method, gateway_type: 'stripe') }
  let!(:order) { place_order(cart: create(:cart, user: customer)) }

  def place_order(cart: nil)
    Orders::OrderCreationService.create_order(
      { customer_name: 'Jane Doe', customer_email: 'jane@example.com', customer_phone: '0900000000',
        user_id: customer.id },
      [{ product_id: product.id, quantity: 2 }]
    ).fetch(:order).tap { |placed| placed.update!(cart: cart) }
  end

  def start_payment(method, status: 'processing', transaction_id: 'pi_1')
    create(:payment, order: order, payment_method: method, status: status, transaction_id: transaction_id,
                     amount: order.total_amount)
  end

  def run(after: 31.minutes)
    travel(after) { described_class.perform_now }
    order.reload
  end

  it 'cancels an order without a payment, and gives back its stock and discount' do
    discount = create(:discount, usage_limit: 1)
    order.apply_discount(discount.code)
    expect(product.reload.stock_quantity).to eq(3)
    run

    expect(order).to have_attributes(status: 'cancelled', payment_status: 'unpaid',
                                     cancellation_reason: 'It was not paid in time')
    expect(product.reload.stock_quantity).to eq(5)
    expect(discount.reload.used_count).to eq(0)
  end

  it 'tells the customer, and does not bother the administrators' do
    run
    run_jobs

    expect(customer.notifications.sole.message).to include('It was not paid in time')
    expect(admin.notifications.where(notification_type: 'order_cancelled_admin')).to be_empty
  end

  it 'waits 30 minutes' do
    expect(run(after: 29.minutes)).to be_pending
    expect(run(after: 31.minutes)).to be_cancelled
  end

  it 'waits 30 minutes again once the customer starts to pay' do
    travel(20.minutes) { start_payment(stripe) }

    expect(run(after: 40.minutes)).to be_pending
    expect(run(after: 51.minutes)).to be_cancelled
  end

  describe 'orders it leaves alone' do
    after { expect(run(after: 2.days)).not_to be_cancelled }

    it('a paid one') { start_payment(stripe).update!(status: 'completed') }
    it('one an administrator has confirmed') { order.update!(status: 'confirmed') }
    it('one that costs nothing') { order.update!(total_amount: 0) }
    it('one an administrator took by hand') { order.update!(cart: nil) }

    %i[cash_on_delivery bank_transfer].each do |trait|
      it "one to be paid by #{trait}, even after a declined card" do
        start_payment(stripe, status: 'failed')
        start_payment(create(:payment_method, trait), status: 'pending', transaction_id: nil)
      end
    end
  end

  it 'cancels an order an administrator took by hand once its customer has tried to pay online' do
    order.update!(cart: nil)
    start_payment(stripe, status: 'failed', transaction_id: nil)

    expect(run).to be_cancelled
  end

  it 'goes on with the other orders when one fails' do
    other = place_order(cart: create(:cart, user: create(:user)))
    allow(Orders::OrderExpiryService).to receive(:expire).and_call_original
    allow(Orders::OrderExpiryService).to receive(:expire).with(order).and_raise('Unexpected')
    run

    expect(order).to be_pending
    expect(other.reload).to be_cancelled
  end

  it 'does not count a real payment as paid once the credentials of its gateway are gone' do
    payment = start_payment(stripe)
    run

    expect(order).to have_attributes(status: 'cancelled', payment_status: 'unpaid')
    expect(payment.reload.status).to eq('cancelled')
  end

  describe 'with a Stripe payment under way' do
    let!(:payment) { start_payment(stripe) }

    before { use_stripe }

    it 'cancels it at Stripe first' do
      stripe_answers(:get, '/payment_intents/pi_1', intent)
      cancelled = stripe_answers(:post, '/payment_intents/pi_1/cancel', intent('canceled'))
      run

      expect(cancelled).to have_been_requested.once
      expect(order).to be_cancelled
      expect(payment.reload.status).to eq('cancelled')
    end

    it 'keeps the order when the money arrived without its webhook' do
      stripe_answers(:get, '/payment_intents/pi_1', intent('succeeded'))
      run

      expect(order).to have_attributes(status: 'pending', payment_status: 'paid')
    end

    it 'keeps the order while the money is on its way from a bank' do
      stripe_answers(:get, '/payment_intents/pi_1', intent('processing'))
      stripe_refuses(:post, '/payment_intents/pi_1/cancel')
      run

      expect(order).to be_pending
      expect(payment.reload.status).to eq('processing')
    end

    it 'tries again later when Stripe does not answer' do
      stub_request(:get, "#{StripeHelpers::API}/payment_intents/pi_1").to_timeout
      run

      expect(order).to be_pending
      expect(product.reload.stock_quantity).to eq(3)
    end

    it 'keeps the order when the customer chooses another way to pay at that moment' do
      stripe_answers(:get, '/payment_intents/pi_1', intent)
      stub_request(:post, "#{StripeHelpers::API}/payment_intents/pi_1/cancel").to_return do
        create(:payment, order: Order.find(order.id), payment_method: create(:payment_method, :cash_on_delivery))
        { body: intent('canceled').to_json }
      end
      run

      expect(order).to be_pending
      expect(product.reload.stock_quantity).to eq(3)
    end
  end

  it 'takes the money of a PayPal payment the customer has approved' do
    use_paypal
    start_payment(create(:payment_method, :paypal), transaction_id: '5O190')
    paypal_answers(:get, '/v2/checkout/orders/5O190', paypal_order('APPROVED'))
    paypal_answers(:post, '/v2/checkout/orders/5O190/capture', paypal_order('COMPLETED', capture: 'COMPLETED'))
    run

    expect(order).to have_attributes(status: 'pending', payment_status: 'paid')
  end
end
