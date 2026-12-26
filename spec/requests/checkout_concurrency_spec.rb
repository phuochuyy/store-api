require 'rails_helper'

# A double click on "Place order", or two tabs: real requests racing each other on separate connections.
RSpec.describe 'Concurrent checkouts', :concurrency, type: :request do
  let(:customer) { create(:user) }
  let(:product) { create(:product, price: 50, stock_quantity: 5) }
  let(:cart) { create(:cart, user: customer) }
  let(:headers) { auth_headers(customer) }
  let(:body) do
    { cart_id: cart.id, shipping_address_id: create(:user_address, user: customer).id,
      shipping_method_id: create(:shipping_method).id }.to_json
  end

  before do
    create(:shipping_zone)
    cart.add_product(product, 2)
    body
    headers
  end

  # Sends one checkout per key at the same moment and returns the responses.
  def race(keys)
    barrier = Concurrent::CyclicBarrier.new(keys.size)
    keys.map do |key|
      Thread.new do
        session = ActionDispatch::Integration::Session.new(Rails.application)
        barrier.wait
        session.post '/api/v1/checkout', params: body, headers: headers.merge('Idempotency-Key' => key)
        session.response
      end
    end.map(&:value)
  end

  it 'places one order for the same key, and answers it to every request' do
    responses = race(['same-key'] * 4)

    expect(responses.map(&:status)).to eq([201] * 4)
    expect(responses.map(&:body).uniq.size).to eq(1)
    expect(Order.count).to eq(1)
    expect(product.reload.stock_quantity).to eq(3)
  end

  it 'places one order for the same cart, whatever the keys' do
    responses = race(%w[key-1 key-2 key-3 key-4])

    expect(responses.map(&:status).tally).to include(201 => 1)
    expect(responses.map(&:status) - [201]).to all(be_in([404, 422]))
    expect(Order.count).to eq(1)
    expect(product.reload.stock_quantity).to eq(3)
  end
end
