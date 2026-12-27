require 'rails_helper'

# Several customers using the same limited code or promotion at the same moment. Each thread
# loads its record first and then all of them go together, which is exactly the interleaving a
# read-check-write counter gets wrong: every request sees a free use and the limit is overrun.
RSpec.describe 'Usage limits under concurrent requests', :concurrency do
  let(:usage_limit) { 3 }
  let(:threads) { 5 }

  def run_concurrently(ids)
    barrier = Concurrent::CyclicBarrier.new(ids.size)

    ids.map do |id|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          prepared = yield(:load, id)
          barrier.wait
          yield(:run, prepared)
        end
      end
    end.map(&:value)
  end

  it 'never lets more orders than usage_limit hold a discount code' do
    discount = create(:discount, usage_limit: usage_limit)
    order_ids = Array.new(threads) { create(:order, :with_items).id }

    results = run_concurrently(order_ids) do |step, value|
      step == :load ? Order.find(value) : value.apply_discount(discount.code)[:success]
    end

    expect(results.count(true)).to eq(usage_limit)
    expect(discount.reload.used_count).to eq(usage_limit)
    expect(Order.where(discount_id: discount.id).count).to eq(usage_limit)
  end

  it 'never lets one customer use a discount code more often than usage_limit_per_customer' do
    discount = create(:discount, usage_limit_per_customer: 2)
    customer = create(:user)
    order_ids = Array.new(threads) { create(:order, :with_items, user: customer).id }

    results = run_concurrently(order_ids) do |step, value|
      step == :load ? Order.find(value) : value.apply_discount(discount.code)[:success]
    end

    expect(results.count(true)).to eq(2)
    expect(discount.reload.used_count).to eq(2)
    expect(customer.orders.where(discount_id: discount.id).count).to eq(2)
  end

  it 'never lets one customer check out several carts at once with a code that works once' do
    create(:shipping_zone)
    discount = create(:discount, usage_limit_per_customer: 1)
    customer = create(:user)
    address = create(:user_address, user: customer)
    shipping_method = create(:shipping_method)
    cart_ids = Array.new(3) { create(:cart, user: customer).tap { |cart| cart.add_product(create(:product), 1) }.id }

    results = run_concurrently(cart_ids) do |step, value|
      next Cart.find(value) if step == :load

      Checkout::CheckoutService.call(user: customer, cart: value, address: address,
                                     shipping_method_id: shipping_method.id, discount_code: discount.code)
    end

    expect(results.pluck(:success)).to contain_exactly(true, false, false)
    expect(results.pluck(:error).compact.uniq).to eq(['Discount usage limit per customer reached'])
    expect(customer.orders.sole.discount).to eq(discount)
    expect(discount.reload.used_count).to eq(1)
  end

  it 'never lets two orders hold the same coupon' do
    discount = create(:discount)
    coupon = discount.coupons.create!(discount_amount: 0)
    order_ids = Array.new(threads) { create(:order, :with_items).id }

    results = run_concurrently(order_ids) do |step, value|
      step == :load ? Order.find(value) : value.apply_discount(coupon.code)[:success]
    end

    expect(results.count(true)).to eq(1)
    expect(discount.reload.used_count).to eq(1)
    expect(coupon.reload.order).to eq(Order.find_by(discount_code: coupon.code))
  end

  it 'never applies a promotion to more orders than usage_limit' do
    promotion = Promotion.create!(name: 'Free shipping', promotion_type: 'shipping_discount', conditions: {},
                                  benefits: { free_shipping: true }, usage_limit: usage_limit)
    order_ids = Array.new(threads) { create(:order, :with_items).id }

    results = run_concurrently(order_ids) do |step, value|
      if step == :load
        Order.find(value)
      else
        Discounts::PromotionService.apply_promotion_to_order(value, promotion.id)[:success]
      end
    end

    expect(results.count(true)).to eq(usage_limit)
    expect(promotion.reload.used_count).to eq(usage_limit)
  end
end
