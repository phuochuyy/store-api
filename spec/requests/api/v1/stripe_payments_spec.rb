require 'rails_helper'

# Card payments through Stripe: the customer pays in the browser, and a webhook completes the payment.
RSpec.describe 'Stripe payments', type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include StripeHelpers

  let(:customer) { create(:user) }
  let(:admin) { create(:user, :admin) }
  let(:product) { create(:product, price: 99.99, stock_quantity: 5) }
  let(:stripe) { create(:payment_method, gateway_type: 'stripe') }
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

  before { use_stripe }

  def pay(with: stripe)
    post '/api/v1/payments', params: { order_id: order.id, payment: { payment_method_id: with.id } }.to_json,
                             headers: auth_headers(customer)
  end

  def start_payment
    stripe_answers(:post, '/payment_intents', intent)
    pay
    expect(response).to have_http_status(:created)
  end

  def paid_payment
    start_payment
    stripe_sends('payment_intent.succeeded', 'pi_1')
    expect(payment.status).to eq('completed')
  end

  def cancel_order
    post "/api/v1/orders/#{order.id}/cancel", params: { reason: 'Changed my mind' }.to_json,
                                              headers: auth_headers(admin)
  end

  def refund(amount, key: 'a')
    post "/api/v1/payments/#{payment.id}/refund", params: { refund: { amount: amount } }.to_json,
                                                  headers: auth_headers(admin).merge('Idempotency-Key' => key)
  end

  describe 'starting a payment' do
    it 'answers what the browser needs to pay, and waits for the money' do
      start_payment

      expect(data['client_secret']).to eq('pi_1_secret_x')
      expect(data['payment']).to include('status' => 'processing', 'transaction_id' => 'pi_1')
      expect(order.reload.payment_status).to eq('unpaid')
      expect(a_request(:post, "#{StripeHelpers::API}/payment_intents").with(
               body: hash_including('amount' => '19998', 'currency' => 'usd',
                                    'metadata' => { 'payment_id' => payment.id.to_s, 'order_id' => order.id.to_s }),
               headers: { 'Idempotency-Key' => /\Apayment-#{payment.id}-/ }
             )).to have_been_made.once
    end

    it 'does not keep the client_secret or show it again' do
      start_payment
      expect(payment.attributes.to_json).not_to include('secret')

      get "/api/v1/payments/#{payment.id}", headers: auth_headers(customer)
      expect(response.body).not_to include('pi_1_secret_x')
    end

    it 'answers the same payment when asked again' do
      start_payment
      stripe_answers(:get, '/payment_intents/pi_1', intent)
      pay

      expect(response).to have_http_status(:created)
      expect(data['client_secret']).to eq('pi_1_secret_x')
      expect(data['payment']['id']).to eq(payment.id)
    end

    it 'finds out that the customer has paid, even before the webhook' do
      start_payment
      stripe_answers(:get, '/payment_intents/pi_1', intent('succeeded'))
      pay

      expect(response).to have_http_status(:created)
      expect(data).not_to include('client_secret')
      expect(order.reload.payment_status).to eq('paid')
    end

    it 'starts a new payment once Stripe has cancelled the previous one' do
      start_payment
      stripe_answers(:get, '/payment_intents/pi_1', intent('canceled'))
      pay
      expect(response).to have_http_status(:unprocessable_content)
      expect(message).to eq('The payment was cancelled; start a new one')

      stripe_answers(:post, '/payment_intents', intent(id: 'pi_2'))
      pay
      expect(data['client_secret']).to eq('pi_2_secret_x')
      expect(order.payments.pluck(:status)).to contain_exactly('cancelled', 'processing')
    end

    it 'fails when Stripe does not answer, and can be tried again' do
      stub_request(:post, "#{StripeHelpers::API}/payment_intents").to_timeout
      pay
      expect(response).to have_http_status(:unprocessable_content)
      expect(message).to eq('The payment gateway did not answer; try again')
      expect(payment.status).to eq('failed')

      stripe_answers(:post, '/payment_intents', intent)
      pay
      expect(response).to have_http_status(:created)
      expect(order.payments.pluck(:status)).to contain_exactly('failed', 'processing')
    end

    it 'fails when Stripe refuses it' do
      stripe_refuses(:post, '/payment_intents', 'Amount must be at least $0.50 usd')
      pay

      expect(response).to have_http_status(:unprocessable_content)
      expect(payment).to have_attributes(status: 'failed', failure_reason: 'Amount must be at least $0.50 usd')
      expect(order.reload).to have_attributes(status: 'pending', payment_status: 'payment_failed')
    end

    it 'is refused in production without a key, rather than simulated' do
      allow(ENV).to receive(:fetch).with('STRIPE_SECRET_KEY', nil).and_return(nil)
      allow(Rails.env).to receive(:production?).and_return(true)
      pay

      expect(response).to have_http_status(:unprocessable_content)
      expect(order.payments).to be_empty
      expect(order.reload.payment_status).to eq('unpaid')
    end
  end

  describe 'the outcome' do
    before { start_payment }

    it 'pays the order when Stripe reports the money' do
      stripe_sends('payment_intent.succeeded', 'pi_1')

      expect(response).to have_http_status(:ok)
      expect(payment.status).to eq('completed')
      expect(order.reload).to have_attributes(status: 'pending', payment_status: 'paid')
    end

    it 'accepts another card after a decline' do
      stripe_sends('payment_intent.payment_failed', 'pi_1')
      expect(payment.status).to eq('failed')
      expect(order.reload.payment_status).to eq('payment_failed')

      stripe_answers(:get, '/payment_intents/pi_1', intent)
      pay
      expect(data['client_secret']).to eq('pi_1_secret_x')

      stripe_sends('payment_intent.succeeded', 'pi_1')
      expect(order.payments.sole).to have_attributes(status: 'completed', failure_reason: nil)
      expect(order.reload.payment_status).to eq('paid')
    end

    it 'follows a payment cancelled at Stripe' do
      stripe_sends('payment_intent.canceled', 'pi_1')

      expect(payment.status).to eq('cancelled')
      expect(order.reload.payment_status).to eq('unpaid')
    end
  end

  describe 'changing the payment method' do
    let(:cash) { create(:payment_method, :cash_on_delivery) }

    before { start_payment }

    it 'cancels the card payment first' do
      cancelled = stripe_answers(:post, '/payment_intents/pi_1/cancel', intent('canceled'))
      pay(with: cash)

      expect(response).to have_http_status(:created)
      expect(cancelled).to have_been_requested
      expect(order.payments.joins(:payment_method).pluck(:gateway_type, :status))
        .to contain_exactly(%w[stripe cancelled], %w[cash_on_delivery pending])
    end

    it 'is refused when the customer has just paid by card' do
      stripe_refuses(:post, '/payment_intents/pi_1/cancel')
      stripe_answers(:get, '/payment_intents/pi_1', intent('succeeded'))
      pay(with: cash)

      expect(response).to have_http_status(:unprocessable_content)
      expect(message).to eq('A payment for this order is already being processed')
      expect(payment.status).to eq('processing')
    end
  end

  it 'keeps the amount of the order while a payment is under way' do
    start_payment
    discount = create(:discount)
    post "/api/v1/orders/#{order.id}/apply_discount", params: { discount_code: discount.code }.to_json,
                                                      headers: auth_headers(customer)

    expect(response).to have_http_status(:unprocessable_content)
    expect(message).to eq(Order::DISCOUNT_LOCKED_ERROR)
    expect(order.reload.total_amount).to eq(199.98.to_d)
  end

  describe 'cancelling the order' do
    it 'cancels a payment under way' do
      start_payment
      cancelled = stripe_answers(:post, '/payment_intents/pi_1/cancel', intent('canceled'))
      cancel_order

      expect(response).to have_http_status(:ok)
      expect(cancelled).to have_been_requested
      expect(payment.status).to eq('cancelled')
    end

    it 'gives the money back when the customer paid at the same moment' do
      start_payment
      stripe_refuses(:post, '/payment_intents/pi_1/cancel')
      stripe_answers(:get, '/payment_intents/pi_1', intent('succeeded'))
      cancel_order
      expect(response).to have_http_status(:ok)

      refunded = stripe_answers(:post, '/refunds', stripe_refund)
      stripe_sends('payment_intent.succeeded', 'pi_1')

      expect(response).to have_http_status(:ok)
      expect(refunded).to have_been_requested
      expect(payment.refunds.sole).to have_attributes(status: 'succeeded', amount: 199.98.to_d)
      expect(order.reload).to have_attributes(status: 'cancelled', payment_status: 'refunded')
    end

    it 'refunds a paid order' do
      paid_payment
      stripe_answers(:post, '/refunds', stripe_refund)
      cancel_order

      expect(response).to have_http_status(:ok)
      expect(order.reload).to have_attributes(status: 'cancelled', payment_status: 'refunded')
    end
  end

  it 'gives back a card payment the order no longer needs, and the order stays paid' do
    start_payment
    transfer = create(:payment, order: order, payment_method: create(:payment_method, :bank_transfer),
                                amount: order.total_amount)
    Payments::OfflinePaymentService.confirm(payment: transfer, confirmed_by: admin)
    stripe_answers(:post, '/refunds', stripe_refund)
    stripe_sends('payment_intent.succeeded', 'pi_1')

    expect(order.payments.find_by!(transaction_id: 'pi_1').status).to eq('refunded')
    expect(transfer.reload.status).to eq('completed')
    expect(order.reload.payment_status).to eq('paid')
  end

  describe 'refunds' do
    before { paid_payment }

    it 'sends the amount in cents, once per refund' do
      stripe_answers(:post, '/refunds', stripe_refund)
      2.times { refund('49.99') }

      expect(response).to have_http_status(:ok)
      sent = payment.refunds.sole
      expect(sent).to have_attributes(status: 'succeeded', gateway_refund_id: 're_1')
      expect(a_request(:post, "#{StripeHelpers::API}/refunds").with(
               body: { 'payment_intent' => 'pi_1', 'amount' => '4999', 'metadata' => { 'refund_id' => sent.id.to_s } },
               headers: { 'Idempotency-Key' => /\Arefund-#{sent.id}-/ }
             )).to have_been_made.once
    end

    it 'waits for a refund that takes time, and holds its amount' do
      stripe_answers(:post, '/refunds', stripe_refund('pending'))
      refund('199.98')
      expect(response).to have_http_status(:ok)
      expect(message).to eq('Refund accepted; the gateway is processing it')
      expect(data['refund']['status']).to eq('pending')
      expect(payment).to have_attributes(status: 'completed', refundable_amount: 0)

      stripe_sends('refund.updated', stripe_refund('succeeded'))
      expect(payment.reload.status).to eq('refunded')
    end

    it 'asks Stripe about a pending refund when no event arrives' do
      stripe_answers(:post, '/refunds', stripe_refund('pending'))
      refund(50)
      stripe_answers(:get, '/refunds/re_1', stripe_refund('succeeded'))
      travel(10.minutes) { RetryPendingRefundsJob.perform_now }

      expect(payment.refunds.sole.status).to eq('succeeded')
      expect(payment.reload.status).to eq('partially_refunded')
    end

    it 'takes back a refund the bank returned, so that the money can be refunded again' do
      stripe_answers(:post, '/refunds', stripe_refund)
      refund('199.98')
      expect(order.reload.payment_status).to eq('refunded')

      stripe_sends('refund.failed', stripe_refund('failed', failure_reason: 'expired_or_canceled_card'))
      expect(payment.refunds.sole).to have_attributes(status: 'failed', failure_reason: 'expired_or_canceled_card')
      expect(payment.reload).to have_attributes(status: 'completed', refundable_amount: 199.98.to_d)
      expect(order.reload.payment_status).to eq('paid')
    end

    it 'looks for a refund without an answer before sending it again after a day' do
      stub_request(:post, "#{StripeHelpers::API}/refunds").to_timeout
      refund(50)
      expect(response).to have_http_status(:unprocessable_content)
      sent = payment.refunds.sole
      expect(sent.status).to eq('pending')

      WebMock.reset!
      found = stripe_refund(id: 're_9', metadata: { refund_id: sent.id.to_s })
      stripe_answers(:get, '/refunds?limit=100&payment_intent=pi_1',
                     { object: 'list', has_more: false, url: '/v1/refunds', data: [stripe_refund, found] })
      travel(25.hours) { RetryPendingRefundsJob.perform_now }

      expect(sent.reload).to have_attributes(status: 'succeeded', gateway_refund_id: 're_9')
    end

    it 'ignores a refund made in the Stripe dashboard' do
      stripe_sends('refund.updated', stripe_refund(id: 're_other'))

      expect(response).to have_http_status(:ok)
      expect(payment.reload.status).to eq('completed')
    end
  end

  describe 'signatures' do
    before { start_payment }

    it 'refuses an event signed more than five minutes ago' do
      stripe_sends('payment_intent.succeeded', 'pi_1', at: 6.minutes.ago)

      expect(response).to have_http_status(:unauthorized)
      expect(payment.status).to eq('processing')
    end

    it 'refuses an event signed the way the simulated gateways sign' do
      body = { id: 'evt_1', type: 'payment_intent.succeeded', data: { object: { id: 'pi_1' } } }.to_json
      signature = OpenSSL::HMAC.hexdigest('SHA256', StripeHelpers::WEBHOOK_SECRET, body)
      post '/api/v1/payments/webhooks/stripe', params: body, headers: { 'X-Webhook-Signature' => "sha256=#{signature}" }

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
