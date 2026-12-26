require 'rails_helper'

# PayPal payments: the customer approves the order on PayPal's site, and the app then captures the money,
# when the webhook arrives or when the shop asks again, whichever comes first.
RSpec.describe 'PayPal payments', type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include PaypalHelpers

  let(:customer) { create(:user) }
  let(:admin) { create(:user, :admin) }
  let(:product) { create(:product, price: 99.99, stock_quantity: 5) }
  let(:paypal) { create(:payment_method, :paypal) }
  let(:order) do
    Orders::OrderCreationService.create_order(
      { customer_name: 'Jane Doe', customer_email: 'jane@example.com', customer_phone: '0900000000',
        user_id: customer.id },
      [{ product_id: product.id, quantity: 2 }]
    ).fetch(:order)
  end
  let(:payment) { order.payments.sole }
  let(:data) { response.parsed_body['data'] }
  let(:message) { response.parsed_body['message'] }

  before { use_paypal }

  def pay(with: paypal)
    post '/api/v1/payments', params: { order_id: order.id, payment: { payment_method_id: with.id } }.to_json,
                             headers: auth_headers(customer)
  end

  def start_payment
    paypal_answers(:post, '/v2/checkout/orders', paypal_order)
    pay
    expect(response).to have_http_status(:created)
  end

  def approve
    paypal_answers(:get, '/v2/checkout/orders/5O190', paypal_order('APPROVED'))
  end

  def capture_answers(status = 'COMPLETED')
    paypal_answers(:post, '/v2/checkout/orders/5O190/capture', paypal_order('COMPLETED', capture: status), status: 201)
  end

  def paid_payment
    start_payment
    approve
    capture_answers
    pay
    expect(payment.status).to eq('completed')
  end

  def cancel_order
    post "/api/v1/orders/#{order.id}/cancel", params: { reason: 'Changed my mind' }.to_json,
                                              headers: auth_headers(admin)
  end

  def refund(amount)
    post "/api/v1/payments/#{payment.id}/refund", params: { refund: { amount: amount } }.to_json,
                                                  headers: auth_headers(admin).merge('Idempotency-Key' => 'a')
  end

  describe 'starting a payment' do
    it 'answers where the customer pays, and waits' do
      start_payment

      expect(data['approval_url']).to eq('https://www.sandbox.paypal.com/checkoutnow?token=5O190')
      expect(data['payment']).to include('status' => 'processing', 'transaction_id' => '5O190')
      expect(order.reload.payment_status).to eq('unpaid')
      expect(a_request(:post, "#{PaypalHelpers::API}/v2/checkout/orders").with do |request|
        body = JSON.parse(request.body)
        expect(body['purchase_units']).to eq([{ 'amount' => { 'currency_code' => 'USD', 'value' => '199.98' },
                                                'custom_id' => payment.id.to_s }])
        expect(body.dig('payment_source', 'paypal', 'experience_context', 'return_url'))
          .to eq('https://shop.example.com/paid')
        expect(request.headers).to include('Authorization' => 'Bearer A21')
        expect(request.headers['Paypal-Request-Id']).to start_with("payment-#{payment.id}-")
      end).to have_been_made.once
    end

    it 'answers the same page when asked again before the customer has approved' do
      start_payment
      paypal_answers(:get, '/v2/checkout/orders/5O190', paypal_order)
      pay

      expect(response).to have_http_status(:created)
      expect(data['approval_url']).to be_present
      expect(data['payment']['id']).to eq(payment.id)
    end

    it 'signs in once for several calls, and again when PayPal revokes the token' do
      start_payment
      stub_request(:get, "#{PaypalHelpers::API}/v2/checkout/orders/5O190")
        .to_return({ status: 401, body: '{}' }, { body: paypal_order.to_json })
      pay

      expect(response).to have_http_status(:created)
      expect(a_request(:post, "#{PaypalHelpers::API}/v1/oauth2/token")
        .with(basic_auth: %w[client secret])).to have_been_made.twice
    end

    it 'fails when PayPal refuses it' do
      paypal_refuses(:post, '/v2/checkout/orders', 'CURRENCY_NOT_SUPPORTED')
      pay

      expect(response).to have_http_status(:unprocessable_content)
      expect(payment).to have_attributes(status: 'failed', failure_reason: 'CURRENCY_NOT_SUPPORTED.')
    end

    it 'fails when PayPal does not answer, and can be tried again' do
      stub_request(:post, "#{PaypalHelpers::API}/v2/checkout/orders").to_timeout
      pay
      expect(message).to eq('The payment gateway did not answer; try again')

      start_payment
      expect(order.payments.pluck(:status)).to contain_exactly('failed', 'processing')
    end
  end

  describe 'taking the money' do
    before { start_payment }

    it 'captures when the customer comes back to the shop' do
      approve
      captured = capture_answers
      pay

      expect(response).to have_http_status(:created)
      expect(data).not_to include('approval_url')
      expect(captured.with(headers: { 'PayPal-Request-Id' => 'capture-5O190' })).to have_been_requested
      expect(payment).to have_attributes(status: 'completed', capture_id: '3C679')
      expect(order.reload).to have_attributes(status: 'pending', payment_status: 'paid')
    end

    it 'captures when the webhook arrives, even if the customer never comes back' do
      approve
      captured = capture_answers
      paypal_sends('CHECKOUT.ORDER.APPROVED', { id: '5O190' })
      expect(response).to have_http_status(:ok)
      expect(order.reload.payment_status).to eq('paid')

      paypal_sends('CHECKOUT.ORDER.APPROVED', { id: '5O190' })
      paypal_sends('PAYMENT.CAPTURE.COMPLETED', paypal_capture)
      expect(response).to have_http_status(:ok)
      expect(captured).to have_been_requested.once
      expect(payment.refunds).to be_empty
    end

    it 'asks PayPal to send the event again when the capture gets no answer' do
      approve
      stub_request(:post, "#{PaypalHelpers::API}/v2/checkout/orders/5O190/capture").to_timeout
      paypal_sends('CHECKOUT.ORDER.APPROVED', { id: '5O190' }, id: 'WH-1')
      expect(response).to have_http_status(:service_unavailable)
      expect(payment.status).to eq('processing')

      capture_answers
      paypal_sends('CHECKOUT.ORDER.APPROVED', { id: '5O190' }, id: 'WH-1')
      expect(response).to have_http_status(:ok)
      expect(payment.reload.status).to eq('completed')
    end

    it 'finds the capture when another request made it first' do
      stub_request(:get, "#{PaypalHelpers::API}/v2/checkout/orders/5O190")
        .to_return({ body: paypal_order('APPROVED').to_json },
                   { body: paypal_order('COMPLETED', capture: 'COMPLETED').to_json })
      paypal_refuses(:post, '/v2/checkout/orders/5O190/capture', 'ORDER_ALREADY_CAPTURED')
      pay

      expect(payment).to have_attributes(status: 'completed', capture_id: '3C679')
    end

    it 'waits for a capture that takes time' do
      approve
      capture_answers('PENDING')
      pay
      expect(response).to have_http_status(:created)
      expect(data).not_to include('approval_url')
      expect(payment).to have_attributes(status: 'processing', capture_id: '3C679')

      paypal_sends('PAYMENT.CAPTURE.COMPLETED', paypal_capture)
      expect(payment.reload.status).to eq('completed')
      expect(order.reload.payment_status).to eq('paid')
    end

    it 'marks the payment failed when a pending capture is declined' do
      approve
      capture_answers('PENDING')
      pay
      paypal_sends('PAYMENT.CAPTURE.DECLINED', paypal_capture('DECLINED'))

      expect(payment.status).to eq('failed')
      expect(order.reload.payment_status).to eq('payment_failed')
    end

    it 'closes a payment PayPal declines, and lets the customer start a new one' do
      approve
      paypal_refuses(:post, '/v2/checkout/orders/5O190/capture', 'INSTRUMENT_DECLINED')
      pay
      expect(response).to have_http_status(:unprocessable_content)
      expect(message).to eq('PayPal declined the payment or it expired; start a new one')
      expect(payment.status).to eq('cancelled')

      paypal_answers(:post, '/v2/checkout/orders', paypal_order.merge(id: '7A222'))
      pay
      expect(response).to have_http_status(:created)
      expect(order.payments.pluck(:transaction_id, :status))
        .to contain_exactly(%w[5O190 cancelled], %w[7A222 processing])
    end
  end

  describe 'a payment that must not go through' do
    before { start_payment }

    it 'is never captured once the order is cancelled' do
      paypal_answers(:get, '/v2/checkout/orders/5O190', paypal_order)
      cancel_order
      expect(response).to have_http_status(:ok)
      expect(payment.status).to eq('cancelled')

      paypal_sends('CHECKOUT.ORDER.APPROVED', { id: '5O190' }) # a capture would be a request without a stub
      expect(response).to have_http_status(:ok)
      expect(payment.reload.status).to eq('cancelled')
    end

    it 'is refunded when it was captured while the order was being cancelled' do
      approve
      stub_request(:post, "#{PaypalHelpers::API}/v2/checkout/orders/5O190/capture").to_return do
        Orders::OrderCancellationService.cancel_order(Order.find(order.id), admin)
        { status: 201, body: paypal_order('COMPLETED', capture: 'COMPLETED').to_json }
      end
      refunded = paypal_answers(:post, '/v2/payments/captures/3C679/refund', { id: '1JU08', status: 'COMPLETED' })
      pay

      expect(response).to have_http_status(:unprocessable_content)
      expect(message).to eq('Order cannot be paid')
      expect(refunded).to have_been_requested
      expect(payment.status).to eq('refunded')
      expect(order.reload).to have_attributes(status: 'cancelled', payment_status: 'refunded')
    end

    it 'keeps the order from being paid another way once PayPal has the money' do
      paypal_answers(:get, '/v2/checkout/orders/5O190', paypal_order('COMPLETED', capture: 'PENDING'))
      pay(with: create(:payment_method, :cash_on_delivery))

      expect(response).to have_http_status(:unprocessable_content)
      expect(message).to eq('A payment for this order is already being processed')
    end
  end

  describe 'refunds' do
    before { paid_payment }

    it 'refunds the capture' do
      paypal_answers(:post, '/v2/payments/captures/3C679/refund', { id: '1JU08', status: 'COMPLETED' }, status: 201)
      refund('49.90')

      expect(response).to have_http_status(:ok)
      sent = payment.refunds.sole
      expect(sent).to have_attributes(status: 'succeeded', gateway_refund_id: '1JU08')
      expect(a_request(:post, "#{PaypalHelpers::API}/v2/payments/captures/3C679/refund").with(
               body: { amount: { currency_code: 'USD', value: '49.90' }, custom_id: sent.id.to_s },
               headers: { 'PayPal-Request-Id' => /\Arefund-#{sent.id}-/ }
             )).to have_been_made.once
      expect(payment.reload.status).to eq('partially_refunded')
    end

    it 'asks about a pending refund until it is done' do
      paypal_answers(:post, '/v2/payments/captures/3C679/refund', { id: '1JU08', status: 'PENDING' })
      refund(50)
      expect(message).to eq('Refund accepted; the gateway is processing it')

      paypal_answers(:get, '/v2/payments/refunds/1JU08', { id: '1JU08', status: 'COMPLETED' })
      travel(10.minutes) { RetryPendingRefundsJob.perform_now }
      expect(payment.refunds.sole.status).to eq('succeeded')
    end

    it 'does not send a refund again after PayPal may have forgotten it' do
      stub_request(:post, "#{PaypalHelpers::API}/v2/payments/captures/3C679/refund").to_timeout
      refund(50)
      WebMock.reset! # sending it would be a request without a stub
      travel(41.days) { RetryPendingRefundsJob.perform_now }

      expect(payment.refunds.sole.status).to eq('pending')
    end

    it 'records a declined refund, and gives its amount back' do
      paypal_refuses(:post, '/v2/payments/captures/3C679/refund', 'REFUND_NOT_ALLOWED')
      refund(50)

      expect(response).to have_http_status(:unprocessable_content)
      expect(payment.refunds.sole).to have_attributes(status: 'failed', failure_reason: 'REFUND_NOT_ALLOWED.')
      expect(payment.reload.refundable_amount).to eq(199.98.to_d)
    end

    it 'follows a refund that fails later, and ignores one it does not know' do
      paypal_answers(:post, '/v2/payments/captures/3C679/refund', { id: '1JU08', status: 'COMPLETED' })
      refund('199.98')
      paypal_sends('PAYMENT.REFUND.FAILED', { id: '1JU08', status: 'FAILED' })
      expect(payment.reload.status).to eq('completed')
      expect(order.reload.payment_status).to eq('paid')

      paypal_sends('PAYMENT.REFUND.FAILED', { id: 'other', status: 'FAILED' })
      expect(response).to have_http_status(:ok)
      expect(data).to eq('ignored' => 'Unknown refund')
    end

    it 'records a dispute' do
      paypal_sends('CUSTOMER.DISPUTE.CREATED',
                   { dispute_id: 'PP-D-1', disputed_transactions: [{ seller_transaction_id: '3C679' }] }, id: 'WH-9')

      expect(response).to have_http_status(:ok)
      expect(payment.reload.metadata['dispute']).to include('event_id' => 'WH-9')
    end
  end

  describe 'signatures' do
    before { start_payment }

    def send_forged(**)
      paypal_sends('PAYMENT.CAPTURE.COMPLETED', paypal_capture, **)
    end

    after do
      expect(payment.status).to eq('processing')
    end

    it 'refuses an event signed by someone else, or meant for another webhook' do
      send_forged(key: OpenSSL::PKey::RSA.new(2048))
      expect(response).to have_http_status(:unauthorized)

      send_forged(webhook_id: 'ANOTHER')
      expect(response).to have_http_status(:unauthorized)
    end

    it 'never reads a certificate from an address that is not PayPal\'s' do
      ['https://evil.example.com/v1/notifications/certs/CERT-1',
       'https://api.sandbox.paypal.com.evil.example.com/v1/notifications/certs/CERT-1',
       'https://api.sandbox.paypal.com@evil.example.com/v1/notifications/certs/CERT-1',
       'http://api.sandbox.paypal.com/v1/notifications/certs/CERT-1',
       'https://api.sandbox.paypal.com/v1/notifications/certs/../../other', 'not a url'].each do |url|
        send_forged(certificate_url: url) # reading it would be a request without a stub
        expect(response).to have_http_status(:unauthorized), url
      end
    end

    it 'refuses an event changed on the way, or not signed at all' do
      body = { id: 'WH-1', event_type: 'PAYMENT.CAPTURE.COMPLETED', resource: paypal_capture }.to_json
      post '/api/v1/payments/webhooks/paypal', params: "#{body} ", headers: paypal_headers(body)
      expect(response).to have_http_status(:unauthorized)

      post '/api/v1/payments/webhooks/paypal', params: body
      expect(response).to have_http_status(:unauthorized)
    end

    it 'asks for the event again when the certificate cannot be read' do
      stub_request(:get, PaypalHelpers::CERTIFICATE_URL).to_timeout
      send_forged

      expect(response).to have_http_status(:service_unavailable)
    end
  end
end
