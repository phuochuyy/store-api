require 'rails_helper'

# Money goes back when an admin refunds a payment, when a paid order is cancelled, and when a return
# is completed.
RSpec.describe 'Refunds', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:customer) { create(:user) }
  let(:admin) { create(:user, :admin) }
  let(:product) { create(:product, price: 100.00, stock_quantity: 5) }
  let(:order) do
    Orders::OrderCreationService.create_order(
      { customer_name: 'Jane Doe', customer_email: 'jane@example.com', customer_phone: '0900000000',
        user_id: customer.id },
      [{ product_id: product.id, quantity: 2 }]
    ).fetch(:order)
  end

  def pay(gateway_type)
    method = create(:payment_method, gateway_type: gateway_type)
    Payments::PaymentProcessingCoreService.process_payment(order: order, payment_method: method).fetch(:payment)
  end

  def cancel
    post "/api/v1/orders/#{order.id}/cancel", params: { reason: 'Customer request' }.to_json,
                                              headers: auth_headers(admin)
  end

  def refund(payment, amount, key:)
    post "/api/v1/payments/#{payment.id}/refund", params: { refund: { amount: amount, reason: 'Late' } }.to_json,
                                                  headers: auth_headers(admin).merge('Idempotency-Key' => key)
  end

  describe 'refunding a payment in parts' do
    let!(:payment) { pay('stripe') } # 200.00

    it 'takes several refunds, until nothing is left' do
      refund(payment, '49.99', key: 'a')
      expect(response).to have_http_status(:ok)
      expect(payment.reload).to have_attributes(status: 'partially_refunded', refundable_amount: 150.01.to_d)

      refund(payment, '150.02', key: 'b')
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq('Refund amount exceeds the 150.01 left to refund')

      refund(payment, '150.01', key: 'b')
      expect(response).to have_http_status(:ok)
      expect(payment.reload.status).to eq('refunded')
      expect(order.reload.payment_status).to eq('refunded')
      expect(payment.refunds.succeeded.pluck(:amount)).to contain_exactly(49.99.to_d, 150.01.to_d)
    end

    it 'refunds once when the same request is sent twice' do
      2.times { refund(payment, 50, key: 'a') }

      expect(response).to have_http_status(:ok)
      expect(payment.refunds.sole.amount).to eq(50)

      refund(payment, 60, key: 'a')
      expect(response).to have_http_status(:unprocessable_content)
      expect(payment.refunds.sole.amount).to eq(50)
    end

    it 'keeps a refund the gateway declined, and lets the money be refunded again' do
      allow_any_instance_of(Payments::Gateways::FakeGateway)
        .to receive(:refund).and_return({ status: 'failed', error: 'Card closed' })
      refund(payment, 200, key: 'a')

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq('Card closed')
      expect(payment.refunds.sole).to have_attributes(status: 'failed', failure_reason: 'Card closed')
      expect(payment.reload).to have_attributes(status: 'completed', refundable_amount: 200)
    end

    it 'holds the amount of a refund the gateway did not answer, and finishes it with the same key' do
      gateway = Payments::Gateways::FakeGateway
      allow_any_instance_of(gateway).to receive(:refund).and_raise(Timeout::Error)
      refund(payment, 150, key: 'a')
      expect(response).to have_http_status(:unprocessable_content)
      expect(payment.refunds.sole).to be_pending

      allow_any_instance_of(gateway).to receive(:refund).and_call_original
      refund(payment, 100, key: 'b')
      expect(response.parsed_body['message']).to eq('Refund amount exceeds the 50.0 left to refund')

      refund(payment, 150, key: 'a')
      expect(response).to have_http_status(:ok)
      expect(payment.refunds.sole).to be_succeeded
      expect(payment.reload.status).to eq('partially_refunded')
    end

    it 'shows a customer the refunds of their payment, without the notes of the shop' do
      refund(payment, 50, key: 'a')
      get "/api/v1/payments/#{payment.id}", headers: auth_headers(customer)

      shown = response.parsed_body['data']
      expect(shown['payment']['refunded_amount']).to eq('50.0')
      expect(shown['refunds'].sole).to include('amount' => '50.0', 'status' => 'succeeded')
      expect(shown['refunds'].sole.keys).not_to include('reason', 'failure_reason')
    end
  end

  describe 'cancelling an order' do
    it 'refunds a card payment in full' do
      payment = pay('stripe')
      cancel

      expect(response).to have_http_status(:ok)
      expect(payment.reload.status).to eq('refunded')
      expect(order.reload).to have_attributes(status: 'cancelled', payment_status: 'refunded')
    end

    it 'refunds the rest of a payment that was already refunded in part' do
      payment = pay('stripe')
      refund(payment, 50, key: 'a')
      cancel

      expect(response).to have_http_status(:ok)
      expect(payment.refunds.succeeded.pluck(:amount)).to contain_exactly(50, 150)
      expect(order.reload).to have_attributes(status: 'cancelled', payment_status: 'refunded')
    end

    it 'cancels when the gateway declines the refund, and leaves the refund to an administrator' do
      payment = pay('stripe')
      allow_any_instance_of(Payments::Gateways::FakeGateway)
        .to receive(:refund).and_return({ status: 'failed', error: 'Card closed' })
      cancel

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['message']).to include('must be sent again by an administrator')
      expect(response.body).not_to include('Card closed')
      expect(payment.reload).to have_attributes(status: 'completed', refundable_amount: 200)
      expect(order.reload).to have_attributes(status: 'cancelled', payment_status: 'paid')
    end

    it 'cancels when the gateway does not answer, and the refund is sent again later' do
      payment = pay('stripe')
      gateway = Payments::Gateways::FakeGateway
      allow_any_instance_of(gateway).to receive(:refund).and_raise(Timeout::Error)
      cancel
      expect(response.parsed_body['message']).to include('the refund is on its way')
      expect(order.reload).to have_attributes(status: 'cancelled', payment_status: 'paid')

      allow_any_instance_of(gateway).to receive(:refund).and_call_original
      RetryPendingRefundsJob.perform_now
      expect(payment.reload.status).to eq('completed') # too recent: the request may still be sending it

      travel(6.minutes) { RetryPendingRefundsJob.perform_now }
      expect(payment.reload.status).to eq('refunded')
      expect(order.reload.payment_status).to eq('refunded')
    end

    it 'cancels a cash on delivery payment that was never collected' do
      payment = pay('cash_on_delivery')
      cancel

      expect(response).to have_http_status(:ok)
      expect(payment.reload.status).to eq('cancelled')
      expect(order.reload).to have_attributes(status: 'cancelled', payment_status: 'unpaid')
    end

    it 'leaves collected cash to be refunded by hand, and says so' do
      payment = pay('cash_on_delivery')
      Payments::OfflinePaymentService.confirm(payment: payment, confirmed_by: admin)
      cancel

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['message']).to include('refund by hand')
      expect(payment.reload.status).to eq('completed')
      expect(order.reload).to have_attributes(status: 'cancelled', payment_status: 'paid')
    end

    it 'gives the discount use back' do
      discount = create(:discount, usage_limit: 1)
      order.apply_discount(discount.code)
      cancel

      expect(response).to have_http_status(:ok)
      expect(discount.reload.used_count).to eq(0)
    end
  end

  describe 'recording a full offline refund' do
    def record(payment, user)
      post "/api/v1/payments/#{payment.id}/record_manual_refund", headers: auth_headers(user)
    end

    it 'records who returned the money and preserves the first acknowledgement on retry' do
      payment = pay('cash_on_delivery')
      Payments::OfflinePaymentService.confirm(payment: payment, confirmed_by: admin)
      record(payment, admin)
      expect(response).to have_http_status(:ok)
      expect(order.reload.payment_status).to eq('refunded')
      expect(payment.refunds.sole).to have_attributes(requested_by: admin, amount: payment.amount, status: 'succeeded')

      record(payment, create(:user, :admin))
      expect(response).to have_http_status(:ok)
      expect(payment.refunds.sole.requested_by).to eq(admin)
    end

    it 'rejects customers and uncollected offline payments' do
      payment = pay('bank_transfer')
      record(payment, customer)
      expect(response).to have_http_status(:forbidden)
      record(payment, admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(payment.reload).to be_pending
    end

    it 'rejects online payments' do
      payment = pay('stripe')
      record(payment, admin)
      expect(response).to have_http_status(:unprocessable_content)
      expect(payment.reload).to be_completed
    end
  end

  describe 'completing a return' do
    def return_one_unit
      order.update!(status: 'delivered', delivered_at: Time.current)
      attributes = { order: order, user: customer, reason: 'Screen arrived cracked', status: 'approved' }
      ReturnRequest.create!(attributes).tap do |rr|
        ReturnItem.create!(return_request: rr, order_item: order.order_items.first, quantity: 1,
                           reason: 'Cracked', condition: 'unopened')
        rr.update!(refund_amount: rr.calculate_refund_amount)
      end
    end

    def complete(return_request)
      patch "/api/v1/returns/#{return_request.id}/complete", headers: auth_headers(admin)
    end

    it 'refunds the returned unit on the card payment' do
      payment = pay('stripe')
      return_request = return_one_unit
      complete(return_request)

      expect(response).to have_http_status(:ok)
      expect(payment.reload.status).to eq('partially_refunded')
      expect(payment.refunds.sole.amount).to eq(100.00)
      expect(order.reload.payment_status).to eq('partially_refunded')
    end

    it 'refunds a second return of the same order' do
      payment = pay('stripe')
      2.times do
        complete(return_one_unit)
        expect(response).to have_http_status(:ok)
      end

      expect(payment.refunds.succeeded.pluck(:amount)).to eq([100, 100])
      expect(order.reload.payment_status).to eq('refunded')
    end

    it 'leaves collected cash to be refunded by hand, and says so' do
      payment = pay('cash_on_delivery')
      Payments::OfflinePaymentService.confirm(payment: payment, confirmed_by: admin)
      complete(return_one_unit)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['message']).to include('refund by hand')
      expect(payment.reload.status).to eq('completed')
    end
  end
end
