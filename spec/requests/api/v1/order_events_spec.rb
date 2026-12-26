require 'rails_helper'

# What the notification service hears about orders. What it makes of that is in its own specs.
RSpec.describe 'Order events', type: :request do
  include NotificationServiceHelper

  let(:customer) { create(:user, email: 'account@example.com') }
  let(:admin) { create(:user, :admin, name: 'Ann') }
  let!(:other_admin) { create(:user, :admin) }
  let(:product) { create(:product, name: 'Shirt', price: 50, stock_quantity: 100) }
  let(:order) { place_order }
  let(:by_ann) { { 'id' => admin.id, 'name' => 'Ann' } }

  before { stub_request(:post, "#{NotificationServiceHelper::URL}/events").to_return(status: 204) }

  def place_order
    Orders::OrderCreationService.create_order(
      { customer_name: 'Jane Doe', customer_email: 'jane@example.com', customer_phone: '0900000000',
        user_id: customer.id },
      [{ product_id: product.id, quantity: 2 }]
    ).fetch(:order)
  end

  def as_admin(verb, path, body = {})
    public_send(verb, "/api/v1#{path}", params: body.to_json,
                                        headers: auth_headers(admin).merge('Idempotency-Key' => 'a'))
  end

  def pay(gateway_type = 'stripe')
    method = create(:payment_method, gateway_type: gateway_type)
    Payments::PaymentProcessingCoreService.process_payment(order: order, payment_method: method).fetch(:payment)
  end

  # [name, payload] of each event the block causes.
  def told(&)
    events_sent(&).map { |event| event.values_at('name', 'payload') }
  end

  describe 'placing an order' do
    let(:variant) { create(:product_variant, product: product, name: 'Large', price: 60, stock_quantity: 50) }

    def checkout
      create(:shipping_zone)
      create(:tax_rate, country_code: 'US', tax_rate: 10)
      cart = create(:cart, user: customer)
      cart.add_product(product, 2, variant: variant)
      body = { cart_id: cart.id, shipping_method_id: create(:shipping_method).id,
               shipping_address_id: create(:user_address, user: customer).id }
      post '/api/v1/checkout', params: body.to_json, headers: auth_headers(customer).merge('Idempotency-Key' => 'a')
    end

    it 'sends the items, the final amounts and the address, with the id of the request' do
      event = events_sent { checkout }.sole
      placed = Order.sole
      sent = event.dig('payload', 'order')

      expect(response).to have_http_status(:created)
      expect(event).to include('name' => 'order_placed', 'uuid' => DomainEvent.sole.uuid,
                               'admin_ids' => a_collection_including(other_admin.id))
      expect(sent).to include('id' => placed.id, 'customer_email' => placed.customer_email,
                              'items' => [{ 'name' => 'Shirt - Large', 'quantity' => 2, 'total_price' => '120.0' }],
                              'shipping_address' => placed.shipping_address_lines)
      expect(sent.values_at('tax_amount', 'total_amount').map(&:to_d)).to eq([placed.tax_amount, placed.total_amount])
      headers = { 'Authorization' => 'Bearer development', 'X-Request-ID' => response.headers['X-Request-ID'] }
      expect(a_request(:post, "#{NotificationServiceHelper::URL}/events").with(headers: headers))
        .to have_been_made.once
    end

    it 'sends the same for an order an administrator takes by hand' do
      body = { order: { customer_name: 'Jane Doe', customer_email: 'jane@example.com', customer_phone: '0900000000' },
               order_items: [{ product_id: product.id, quantity: 2 }] }
      name, payload = told { as_admin(:post, '/orders', body) }.sole

      expect(response).to have_http_status(:created)
      expect(name).to eq('order_placed')
      expect(payload['order']).to include('customer_email' => 'jane@example.com', 'total_amount' => '100.0',
                                          'shipping_address' => [])
    end

    it 'sends nothing when the order is not placed after all' do
      allow_any_instance_of(Cart).to receive(:completed!).and_raise(ActiveRecord::StatementInvalid)

      expect(told { checkout }).to be_empty
      expect(response).to have_http_status(:internal_server_error)
      expect([Order.count, DomainEvent.count]).to eq([0, 0])
    end

    it 'places the order while Redis is down, and sends the event once it is back' do
      allow(RelayDomainEventsJob).to receive(:perform_later).and_raise(RedisClient::CannotConnectError)
      allow(Sentry).to receive(:capture_exception)

      expect(told { checkout }).to be_empty
      expect(response).to have_http_status(:created)
      expect(Sentry).to have_received(:capture_exception).with(an_instance_of(RedisClient::CannotConnectError))
      expect(told { RelayDomainEventsJob.perform_now }.map(&:first)).to eq(['order_placed'])
    end
  end

  describe 'paying' do
    before { order }

    it 'is told once the money is in, and once' do
      expect(told { pay }.map(&:first)).to eq(['order_paid'])
      expect(told { order.payments.sole.update!(gateway_response: { seen: 'twice' }) }).to be_empty
    end

    it 'waits for the money of a cash payment' do
      payment = nil
      expect(told { payment = pay('cash_on_delivery') }).to be_empty
      expect(told { as_admin(:post, "/payments/#{payment.id}/confirm") }.map(&:first)).to eq(['order_paid'])
    end
  end

  it 'says who confirmed, shipped and delivered an order' do
    order
    ship = { tracking_number: 'TRK1', carrier: 'UPS' }
    sent = told do
      as_admin(:post, "/orders/#{order.id}/confirm")
      as_admin(:post, "/orders/#{order.id}/ship", ship)
      as_admin(:post, "/orders/#{order.id}/deliver")
    end

    expect(sent.map(&:first)).to eq(%w[order_confirmed order_shipped order_delivered])
    expect(sent.map { |_, payload| payload['by'] }).to all(eq(by_ann))
    expect(sent[1].last).to include(ship.stringify_keys)
  end

  it 'gives the reason of a cancellation, and says that the money went back' do
    order
    pay
    cancelled, refunded = told { as_admin(:post, "/orders/#{order.id}/cancel", reason: 'Out of stock') }

    expect(cancelled).to match(['order_cancelled', a_hash_including('reason' => 'Out of stock', 'by' => by_ann)])
    expect(refunded).to match(['refund_succeeded', a_hash_including('refund' => a_hash_including('amount' => '100.0'))])
  end

  describe 'refunding' do
    it 'gives the reason when it fails' do
      order
      payment = pay
      allow_any_instance_of(Payments::Gateways::FakeGateway)
        .to receive(:refund).and_return({ status: 'failed', error: 'Card closed' })
      name, payload = told do
        as_admin(:post, "/payments/#{payment.id}/refund", refund: { amount: 40, reason: 'Late' })
      end.sole

      expect(name).to eq('refund_failed')
      expect(payload['refund']).to include('amount' => '40.0', 'failure_reason' => 'Card closed')
    end

    it 'is told once cash was given back' do
      order
      payment = pay('cash_on_delivery')
      Payments::OfflinePaymentService.confirm(payment: payment, confirmed_by: admin)
      sent = told { 2.times { Payments::OfflinePaymentService.record_refund(payment: payment, admin: admin) } }

      expect(sent.map(&:first)).to eq(['refund_succeeded'])
    end
  end

  describe 'returning items' do
    let!(:return_request) do
      order.update!(status: 'delivered', delivered_at: Time.current)
      Returns::ReturnProcessingService.create_return_request(
        order, customer, [{ order_item_id: order.order_items.sole.id, quantity: 1 }], reason: 'Two sizes too small'
      ).fetch(:return_request)
    end

    it 'is told when it is approved, and when it is completed' do
      expect(told { as_admin(:patch, "/returns/#{return_request.id}/approve") }.map(&:first)).to eq(['return_approved'])

      completed = told { as_admin(:patch, "/returns/#{return_request.id}/complete") }
      expect(response).to have_http_status(:ok)
      expect(completed.map(&:first)).to include('return_completed')
    end

    it 'gives the reason when it is declined, once' do
      name, payload = told do
        2.times { as_admin(:patch, "/returns/#{return_request.id}/reject", rejection_reason: 'Worn') }
      end.sole

      expect(response).to have_http_status(:unprocessable_content)
      expect([name,
              payload['return_request']]).to match(['return_rejected', a_hash_including('rejection_reason' => 'Worn')])
    end
  end

  it 'reports stock that runs out, but not stock that is only getting low' do
    low, critical = [8, 3].map { |left| create(:product, name: "#{left} left", stock_quantity: left) }
    sent = told { [low, critical].each { |item| StockAlert.check_and_create_alerts_for_product(item) } }

    expect(sent.sole.last['stock_alert']).to include('product_name' => '3 left', 'alert_type' => 'critical_stock',
                                                     'severity_level' => 'high', 'current_stock' => 3)
    expect(StockAlert.order(:current_stock).pluck(:notification_sent)).to eq([true, false])
  end

  it 'leaves the account emails, which are whole pages, out of the common layout' do
    email = EmailVerificationMailer.verification_email(create(:user, email_verification_token: 'abc')).deliver_now

    [email.html_part, email.text_part].each do |part|
      expect(part.body.decoded.scan('sent automatically').size).to eq(1)
    end
  end
end
