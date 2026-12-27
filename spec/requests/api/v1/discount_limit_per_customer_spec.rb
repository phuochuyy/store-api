require 'rails_helper'

# usage_limit_per_customer: how many orders of one customer may use a discount.
RSpec.describe 'Discount limit per customer', type: :request do
  let(:customer) { create(:user) }
  let!(:discount) { create(:discount, code: 'WELCOME', value: 10, usage_limit_per_customer: 1) }
  let(:refusal) { 'Discount usage limit per customer reached' }

  def api(verb, path, body = {}, as: customer, **headers)
    public_send(verb, "/api/v1#{path}", params: body.to_json, headers: auth_headers(as).merge(headers))
    response
  end

  def message = response.parsed_body['message']

  def new_order(user = customer) = create(:order, :with_items, user: user)

  def apply(order, code = 'WELCOME', as: order.user)
    api(:post, "/orders/#{order.id}/apply_discount", { discount_code: code }, as: as)
  end

  def validate(as: customer)
    api(:post, '/discounts/validate', { code: 'WELCOME', order_amount: 200 }, as: as)
  end

  describe 'at checkout' do
    let(:cart) { create(:cart, user: customer).tap { |cart| cart.add_product(create(:product, price: 100), 1) } }
    let(:request_body) do
      { cart_id: cart.id, shipping_address_id: create(:user_address, user: customer).id,
        shipping_method_id: create(:shipping_method).id, discount_code: 'WELCOME' }
    end

    before { create(:shipping_zone) }

    it 'accepts the code the first time' do
      expect(api(:post, '/checkout', request_body, 'Idempotency-Key' => 'key')).to have_http_status(:created)
      expect(customer.orders.sole.discount).to eq(discount)
    end

    it 'refuses a code the customer has used, in the preview and in the order' do
      apply(new_order)

      expect(api(:post, '/checkout/preview', request_body)).to have_http_status(:unprocessable_content)
      expect(message).to eq(refusal)

      expect(api(:post, '/checkout', request_body, 'Idempotency-Key' => 'key'))
        .to have_http_status(:unprocessable_content)
      expect(message).to eq(refusal)
      expect(customer.orders.count).to eq(1)
      expect(cart.reload).to be_active
      expect(discount.reload.used_count).to eq(1)
    end
  end

  describe 'on an order' do
    it 'refuses a second order of the same customer, and takes no use for it' do
      apply(new_order)
      second = new_order

      expect(apply(second)).to have_http_status(:unprocessable_content)
      expect(message).to eq(refusal)
      expect(second.reload).to have_attributes(discount_id: nil, discount_amount: 0)
      expect(discount.reload.used_count).to eq(1)
    end

    it 'leaves other customers their uses' do
      apply(new_order)

      expect(apply(new_order(create(:user)))).to have_http_status(:ok)
      expect(discount.reload.used_count).to eq(2)
    end

    it "counts the customer's uses, whoever applies the code" do
      admin = create(:user, :admin)
      apply(new_order(admin))

      expect(apply(new_order, as: admin)).to have_http_status(:ok)
      expect(apply(new_order, as: admin)).to have_http_status(:unprocessable_content)
    end

    it 'accepts the code again on the order that has it' do
      order = new_order

      2.times { expect(apply(order)).to have_http_status(:ok) }
      expect(discount.reload.used_count).to eq(1)
    end

    it 'gives the use back when the code is removed' do
      order = new_order
      apply(order)
      api(:delete, "/orders/#{order.id}/remove_discount")

      expect(apply(new_order)).to have_http_status(:ok)
    end

    it 'gives the use back when the order is cancelled' do
      order = new_order
      apply(order)
      api(:post, "/orders/#{order.id}/cancel", as: create(:user, :admin))

      expect(apply(new_order)).to have_http_status(:ok)
    end

    it "keeps an order's code when the customer has used up the one it would switch to" do
      apply(new_order)
      order = new_order
      other = create(:discount, value: 5)
      apply(order, other.code)

      expect(apply(order)).to have_http_status(:unprocessable_content)
      expect(order.reload.discount).to eq(other)
      expect([discount.reload.used_count, other.reload.used_count]).to eq([1, 1])
    end

    it 'counts coupons of the discount too, and leaves a refused one unused' do
      first, second = Array.new(2) { discount.coupons.create!(discount_amount: 0) }
      expect(apply(new_order, first.code)).to have_http_status(:ok)

      expect(apply(new_order, second.code)).to have_http_status(:unprocessable_content)
      expect(message).to eq(refusal)
      expect(second.reload).to have_attributes(status: 'active', order: nil)
    end

    it 'allows as many orders as the limit says' do
      discount.update!(usage_limit_per_customer: 2)

      statuses = Array.new(3) { apply(new_order).status }
      expect(statuses).to eq([200, 200, 422])
    end

    it 'has no limit unless one is set' do
      discount.update!(usage_limit_per_customer: nil)

      3.times { expect(apply(new_order)).to have_http_status(:ok) }
    end
  end

  it 'says so when the customer validates the code' do
    expect(validate).to have_http_status(:ok)
    apply(new_order)

    expect(validate).to have_http_status(:unprocessable_content)
    expect(message).to eq(refusal)
    expect(validate(as: create(:user))).to have_http_status(:ok)
  end
end
