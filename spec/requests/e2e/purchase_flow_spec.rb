require 'rails_helper'

# The whole purchase through the public API. Each step of phase E extends it.
RSpec.describe 'Purchase flow', type: :request do
  include NotificationServiceHelper

  let(:customer) { create(:user) }
  let(:admin) { create(:user, :admin) }
  let(:shirt) { create(:product, price: 50) }
  let(:large) { create(:product_variant, product: shirt, price: 60, stock_quantity: 5) }
  let(:shipping_method) { create(:shipping_method) }
  let(:payment_method) { create(:payment_method, gateway_type: 'stripe') }

  before do
    create(:shipping_zone)
    create(:tax_rate, country_code: 'US', tax_rate: 10)
  end

  def api(verb, path, as:, body: nil, headers: {})
    public_send(verb, "/api/v1#{path}", params: body&.to_json, headers: auth_headers(as).merge(headers))
    expect(response).to have_http_status(:success), -> { "#{verb.upcase} #{path}: #{response.status} #{response.body}" }
    response.parsed_body['data']
  end

  # Those that the notification service gets, once the jobs run.
  def events_told
    clear_enqueued_jobs # the events are still there
    events_sent { RelayDomainEventsJob.perform_now }.pluck('name')
  end

  it 'cart, preview, checkout, payment, delivery' do
    cart_id = api(:get, '/carts', as: customer).dig('cart', 'id')
    api(:post, "/carts/#{cart_id}/items", as: customer, body: {
          cart_item: { product_id: shirt.id, product_variant_id: large.id, quantity: 2 }
        })

    order_request = { cart_id: cart_id, shipping_method_id: shipping_method.id,
                      shipping_address_id: create(:user_address, user: customer).id }
    preview = api(:post, '/checkout/preview', as: customer, body: order_request)
    expect(preview['can_checkout']).to be(true)

    placed = api(:post, '/checkout', as: customer, body: order_request, headers: { 'Idempotency-Key' => 'order-1' })
    order = Order.find(placed.dig('order', 'id'))
    expect(order.total_amount).to eq(preview.dig('quote', 'total').to_d)
    expect(large.reload.stock_quantity).to eq(3)

    payment = { payment_method_id: payment_method.id }
    api(:post, '/payments', as: customer, body: { order_id: order.id, payment: payment })
    expect(order.payments.sole).to have_attributes(status: 'completed', amount: order.total_amount)

    api(:post, "/orders/#{order.id}/confirm", as: admin)
    api(:post, "/orders/#{order.id}/ship", as: admin, body: { tracking_number: 'TRK1', carrier: 'UPS' })
    api(:post, "/orders/#{order.id}/deliver", as: admin)
    expect(order.reload).to have_attributes(status: 'delivered', payment_status: 'paid')
    expect(events_told).to include('order_placed', 'order_paid', 'order_confirmed', 'order_shipped', 'order_delivered')

    history = api(:get, "/orders/#{order.id}/events", as: admin)['events']
    expect(history.map { |event| [event['event'], event.dig('actor', 'id')] }).to eq(
      [['order_placed', customer.id], ['payment_started', customer.id], ['payment_completed', customer.id],
       ['order_confirmed', admin.id], ['order_shipped', admin.id], ['order_delivered', admin.id]]
    )

    get "/api/v1/orders/#{order.id}/invoice", headers: auth_headers(customer)
    expect(response).to have_http_status(:ok)
    expect(response.body).to start_with('%PDF')

    # The next visit starts with a new, empty cart.
    expect(api(:get, '/carts', as: customer)).to include('cart_items' => [], 'cart' => include('status' => 'active'))
  end
end
