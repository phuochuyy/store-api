require 'rails_helper'

# Single-use coupon codes (KI-040), used wherever a discount code is accepted. The discount's own
# code can be used many times, so a customer who only has a coupon must never see it.
RSpec.describe 'Coupon codes', type: :request do
  let(:customer) { create(:user) }
  let(:discount) { create(:discount, code: 'PARTNERS', value: 10) }
  let(:coupon) { discount.coupons.create!(discount_amount: 0) }

  def api(verb, path, body = {}, as: customer, **headers)
    public_send(verb, "/api/v1#{path}", params: body.to_json, headers: auth_headers(as).merge(headers))
    response
  end

  def new_order(user = customer) = create(:order, :with_items, user: user)

  def apply(order, code = coupon.code)
    api(:post, "/orders/#{order.id}/apply_discount", { discount_code: code }, as: order.user)
  end

  def validate(code = coupon.code)
    api(:post, '/discounts/validate', { code: code, order_amount: 200 })
  end

  # [uses of the discount, status of the coupon, order holding it]
  def state
    [discount.reload.used_count, coupon.reload.status, coupon.order]
  end

  describe 'at checkout' do
    let(:cart) { create(:cart, user: customer).tap { |cart| cart.add_product(create(:product, price: 100), 1) } }
    let(:request_body) do
      { cart_id: cart.id, shipping_address_id: create(:user_address, user: customer).id,
        shipping_method_id: create(:shipping_method).id, discount_code: coupon.code.downcase }
    end

    before { create(:shipping_zone) }

    it 'is quoted without being used, then used by the order' do
      quote = api(:post, '/checkout/preview', request_body).parsed_body.dig('data', 'quote')
      expect(quote).to include('discount_code' => coupon.code, 'discount_amount' => '10.0')
      expect(state).to eq([0, 'active', nil])

      api(:post, '/checkout', request_body, 'Idempotency-Key' => 'key')
      expect(response).to have_http_status(:created)
      expect(response.body).not_to include('PARTNERS')
      order = customer.orders.sole
      expect(order).to have_attributes(discount_id: discount.id, discount_code: coupon.code, discount_amount: 10)
      expect(state).to eq([1, 'used', order])
    end

    it 'places no order when someone else takes the coupon meanwhile' do
      allow_any_instance_of(Coupon).to receive(:redeem!).and_return(false)

      api(:post, '/checkout', request_body, 'Idempotency-Key' => 'key')

      expect(response.parsed_body['message']).to eq('Discount usage limit reached')
      expect(Order.count).to eq(0)
      expect(state).to eq([0, 'active', nil])
    end
  end

  describe 'on an order' do
    it 'works once' do
      order = new_order
      expect(apply(order)).to have_http_status(:ok)
      expect(response.body).to include(coupon.code)
      expect(response.body).not_to include('PARTNERS')
      expect(state).to eq([1, 'used', order])

      expect(apply(new_order).parsed_body['message']).to eq('Invalid discount code')
      expect(validate.parsed_body['message']).to eq('Invalid discount code')
      expect(state).to eq([1, 'used', order])
    end

    it 'can be applied again to the order that holds it' do
      order = new_order
      2.times { expect(apply(order)).to have_http_status(:ok) }

      expect(state).to eq([1, 'used', order])
    end

    it 'can be used again once removed' do
      order = new_order
      apply(order)
      api(:delete, "/orders/#{order.id}/remove_discount")
      expect(state).to eq([0, 'active', nil])

      expect(apply(new_order(create(:user)))).to have_http_status(:ok)
    end

    it 'can be used again once the order is cancelled' do
      order = new_order
      apply(order)
      expect(api(:post, "/orders/#{order.id}/cancel", as: create(:user, :admin))).to have_http_status(:ok)

      expect(state).to eq([0, 'active', nil])
    end

    it "replaces the discount's own code, even when that held the last use" do
      discount.update!(usage_limit: 1)
      order = new_order
      apply(order, 'PARTNERS')
      expect(apply(order)).to have_http_status(:ok)

      expect(state).to eq([1, 'used', order])
      expect(order.reload.discount_code).to eq(coupon.code)
    end

    it 'stays on the order when the code it would switch to has no use left' do
      order = new_order
      apply(order)
      full = create(:discount, usage_limit: 1, used_count: 1)
      expect(apply(order, full.code).parsed_body['message']).to eq('Discount usage limit reached')

      expect(state).to eq([1, 'used', order])
      expect(order.reload).to have_attributes(discount_code: coupon.code, discount_amount: 20)
    end
  end

  describe 'validating' do
    it "answers the coupon's code, not the discount's" do
      expect(validate.parsed_body['data']).to include('valid' => true, 'discount_amount' => '20.0')
      expect(response.parsed_body.dig('data', 'discount', 'code')).to eq(coupon.code)
      expect(response.body).not_to include('PARTNERS')
    end

    it 'refuses a coupon issued to another customer' do
      coupon.update!(user: create(:user))
      expect(validate).to have_http_status(:unprocessable_content)

      coupon.update!(user: customer)
      expect(validate).to have_http_status(:ok)
    end

    it 'refuses a cancelled coupon, and one whose discount is over' do
      other = discount.coupons.create!(discount_amount: 0).tap(&:cancel!)
      expect(validate(other.code)).to have_http_status(:unprocessable_content)

      discount.update!(start_date: 3.days.ago, end_date: 1.day.ago)
      expect(validate).to have_http_status(:unprocessable_content)
    end
  end
end
