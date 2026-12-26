require 'rails_helper'

# What the customer and the administrators are told about an order: by email and in the app.
RSpec.describe 'Order emails and notifications', type: :request do
  include JobHelper

  let(:customer) { create(:user, email: 'account@example.com') }
  let(:admin) { create(:user, :admin, name: 'Ann') }
  let!(:other_admin) { create(:user, :admin) }
  let(:product) { create(:product, name: 'Shirt', price: 50, stock_quantity: 10) }
  let(:order) { place_order }

  before { ActionMailer::Base.deliveries.clear }

  def place_order(user: customer)
    Orders::OrderCreationService.create_order(
      { customer_name: 'Jane Doe', customer_email: 'jane@example.com', customer_phone: '0900000000',
        user_id: user&.id },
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

  # Runs the block, and returns the emails it caused.
  def emails(&)
    run_jobs
    before = ActionMailer::Base.deliveries.size
    perform_enqueued_jobs(&)
    ActionMailer::Base.deliveries.drop(before)
  end

  def text(email) = email.text_part.body.decoded
  def html(email) = email.html_part.body.decoded

  describe 'placing an order' do
    let(:variant) { create(:product_variant, product: product, name: 'Large', price: 60, stock_quantity: 5) }

    def checkout
      create(:shipping_zone)
      create(:tax_rate, country_code: 'US', tax_rate: 10)
      cart = create(:cart, user: customer)
      cart.add_product(product, 2, variant: variant)
      body = { cart_id: cart.id, shipping_method_id: create(:shipping_method).id,
               shipping_address_id: create(:user_address, user: customer).id }
      post '/api/v1/checkout', params: body.to_json, headers: auth_headers(customer).merge('Idempotency-Key' => 'a')
    end

    it 'sends the items, the final amounts and the address after a checkout' do
      email = emails { checkout }.sole
      placed = Order.sole

      expect(response).to have_http_status(:created)
      expect(email).to have_attributes(to: [placed.customer_email], subject: "Order ##{placed.id} received - Store API")
      [text(email), html(email)].each do |body|
        expect(body).to include('Shirt - Large', '120.00 USD', placed.money(placed.tax_amount),
                                placed.money(placed.total_amount), placed.shipping_address_snapshot['address_line1'])
      end
      expect(customer.notifications.sole).to have_attributes(notification_type: 'order_placed',
                                                             metadata: { 'order_id' => placed.id })
    end

    it 'sends the same email for an order an administrator takes by hand, to somebody without an account' do
      body = { order: { customer_name: 'Jane Doe', customer_email: 'jane@example.com', customer_phone: '0900000000' },
               order_items: [{ product_id: product.id, quantity: 2 }] }
      email = emails { as_admin(:post, '/orders', body) }.sole

      expect(response).to have_http_status(:created)
      expect(email.to).to eq(['jane@example.com'])
      expect(text(email)).to include('2 x Shirt: 100.00 USD', 'Total: 100.00 USD')
      expect(text(email)).not_to include('We will ship it to')
    end

    it 'sends nothing when the order is not placed after all' do
      allow_any_instance_of(Cart).to receive(:completed!).and_raise(ActiveRecord::StatementInvalid)

      expect(emails { checkout }).to be_empty
      expect(response).to have_http_status(:internal_server_error)
      expect(Order.count).to eq(0)
      expect(DomainEvent.count).to eq(0)
    end

    it 'places the order while Redis is down, and sends the email once it is back' do
      allow(RelayDomainEventsJob).to receive(:perform_later).and_raise(RedisClient::CannotConnectError)
      allow(Sentry).to receive(:capture_exception)

      expect(emails { checkout }).to be_empty
      expect(response).to have_http_status(:created)
      expect(Sentry).to have_received(:capture_exception).with(an_instance_of(RedisClient::CannotConnectError))
      expect(emails { RelayDomainEventsJob.perform_now }.sole.subject).to include('received')
    end

    it 'escapes what the customer typed' do
      order.update!(customer_name: '<b>Jane</b>')
      email = emails { Orders::Events.publish('order_placed', order) }.sole

      expect(html(email)).to include('&lt;b&gt;Jane&lt;/b&gt;')
      expect(text(email)).to include('<b>Jane</b>')
    end
  end

  describe 'paying' do
    before { order }

    it 'sends one email once the money is in' do
      email = emails { pay }.sole

      expect(email.subject).to include("Payment received for order ##{order.id}")
      expect(text(email)).to include('We received your payment of 100.00 USD')
      expect(emails { order.payments.sole.update!(gateway_response: { seen: 'twice' }) }).to be_empty
    end

    it 'waits for the money of a cash payment' do
      payment = nil
      expect(emails { payment = pay('cash_on_delivery') }).to be_empty
      expect(emails { as_admin(:post, "/payments/#{payment.id}/confirm") }.sole.subject).to include('Payment received')
    end
  end

  describe 'fulfilling an order' do
    it 'confirms in the app only' do
      order
      expect(emails { as_admin(:post, "/orders/#{order.id}/confirm") }).to be_empty

      expect(customer.notifications.sole.message)
        .to eq("Your order ##{order.id} has been confirmed and is being processed.")
      expect(other_admin.notifications.sole.message).to eq("Order ##{order.id} has been confirmed by Ann.")
      expect(admin.notifications).to be_empty
    end

    it 'sends the tracking number and link when it ships, then an email when it arrives' do
      order.update!(status: 'confirmed')
      shipped = emails { as_admin(:post, "/orders/#{order.id}/ship", tracking_number: 'TRK1', carrier: 'UPS') }.sole

      expect(text(shipped)).to include('Tracking number: TRK1', 'Carrier: UPS', 'http://shop.example.com/track/TRK1')
      expect(html(shipped)).to include('href="http://shop.example.com/track/TRK1"')

      delivered = emails { as_admin(:post, "/orders/#{order.id}/deliver") }.sole
      expect(text(delivered)).to include("Your order ##{order.id} has been delivered successfully!")
      expect(customer.notifications.pluck(:notification_type)).to contain_exactly('order_shipped', 'order_delivered')
    end
  end

  it 'gives the reason of a cancellation, and says that the money went back' do
    order
    pay
    sent = emails { as_admin(:post, "/orders/#{order.id}/cancel", reason: 'Out of stock') }

    expect(sent.map(&:subject)).to match([/cancelled/, /Refund for order/])
    expect(text(sent.first)).to include("Your order ##{order.id} has been cancelled. Reason: Out of stock")
    expect(text(sent.last)).to include('We refunded 100.00 USD')
  end

  describe 'refunding' do
    it 'tells the administrators, not the customer, when a refund fails' do
      order
      payment = pay
      run_jobs
      customer.notifications.delete_all
      allow_any_instance_of(Payments::Gateways::FakeGateway)
        .to receive(:refund).and_return({ status: 'failed', error: 'Card closed' })
      sent = emails { as_admin(:post, "/payments/#{payment.id}/refund", refund: { amount: 40, reason: 'Late' }) }

      expect(sent).to be_empty
      expect(customer.notifications).to be_empty
      expect([admin, other_admin].map { |user| user.notifications.sole.message })
        .to all(include('The refund of 40.00 USD', 'Reason: Card closed'))
    end

    it 'sends an email once cash was given back' do
      order
      payment = pay('cash_on_delivery')
      Payments::OfflinePaymentService.confirm(payment: payment, confirmed_by: admin)
      sent = emails { 2.times { Payments::OfflinePaymentService.record_refund(payment: payment, admin: admin) } }

      expect(sent.sole.subject).to include('Refund for order')
    end
  end

  describe 'returning items' do
    let(:return_request) do
      order.update!(status: 'delivered', delivered_at: Time.current)
      Returns::ReturnProcessingService.create_return_request(
        order, customer, [{ order_item_id: order.order_items.sole.id, quantity: 1 }], reason: 'Two sizes too small'
      ).fetch(:return_request)
    end

    before { return_request }

    it 'sends an email when it is approved, and when it is completed' do
      approved = emails { as_admin(:patch, "/returns/#{return_request.id}/approve") }.sole
      expect(text(approved)).to include("Your return for order ##{order.id} has been approved")

      completed = emails { as_admin(:patch, "/returns/#{return_request.id}/complete") }
      expect(response).to have_http_status(:ok)
      expect(completed.map(&:subject)).to include(a_string_including('Return completed'))
    end

    it 'gives the reason when it is declined, once' do
      sent = emails do
        2.times { as_admin(:patch, "/returns/#{return_request.id}/reject", rejection_reason: 'Worn') }
      end

      expect(response).to have_http_status(:unprocessable_content)
      expect(text(sent.sole)).to include('Reason: Worn')
    end
  end

  it 'leaves the account emails, which are whole pages, out of the common layout' do
    email = EmailVerificationMailer.verification_email(create(:user, email_verification_token: 'abc')).deliver_now

    expect(html(email).scan('sent automatically').size).to eq(1)
    expect(text(email).scan('sent automatically').size).to eq(1)
  end
end
