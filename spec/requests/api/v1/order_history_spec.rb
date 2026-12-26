require 'swagger_helper'

RSpec.describe 'Order history API', type: :request do
  extend ContractSchemas

  let(:customer) { create(:user) }
  let(:admin) { create(:user, :admin, name: 'Ann') }
  let(:current_user) { customer }
  let(:Authorization) { auth_headers(current_user)['Authorization'] }
  let(:order) { create(:order, :with_items, user: customer).tap(&:update_total_amount) }
  let(:order_id) { order.id }

  def as(user, verb, path, body = {})
    public_send(verb, "/api/v1#{path}", params: body.to_json,
                                        headers: auth_headers(user).merge('Idempotency-Key' => SecureRandom.uuid))
    expect(response).to have_http_status(:success), -> { "#{verb} #{path}: #{response.status} #{response.body}" }
    response.parsed_body['data']
  end

  def history = order.events.order(:id)
  def pay(gateway_type) = as(customer, :post, '/payments', { order_id: order.id, payment: payment(gateway_type) })
  def payment(gateway_type) = { payment_method_id: create(:payment_method, gateway_type: gateway_type).id }

  path '/api/v1/orders/{order_id}/events' do
    parameter name: :order_id, in: :path, type: :integer

    get 'Get the history of an order' do
      tags 'Orders'
      security [{ bearerAuth: [] }]
      produces 'application/json'

      before do
        as(admin, :post, "/orders/#{order.id}/notes", { note: 'Call first' })
        as(admin, :post, "/orders/#{order.id}/confirm")
      end

      response '200', 'the customer, without what is internal' do
        schema envelope({ events: { type: :array, items: ref('OrderEvent') } })
        run_test! do |response|
          events = response.parsed_body.dig('data', 'events')
          expect(events.pluck('event')).to eq(%w[order_placed order_confirmed])
          expect(events.last).to include('from_state' => 'pending', 'to_state' => 'confirmed')
          expect(response.body).not_to include('actor', 'Ann', 'Call first')
        end
      end

      response '200', 'an admin sees everything' do
        let(:current_user) { admin }

        schema envelope({ events: { type: :array, items: ref('OrderEvent') } })
        run_test! do |response|
          events = response.parsed_body.dig('data', 'events')
          expect(events.pluck('event')).to eq(%w[order_placed note order_confirmed])
          expect(events.pluck('actor')).to eq([nil, *[{ 'id' => admin.id, 'name' => 'Ann' }] * 2])
        end
      end

      response '404', "another customer's order" do
        let(:current_user) { create(:user) }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  path '/api/v1/orders/{order_id}/notes' do
    parameter name: :order_id, in: :path, type: :integer

    post 'Add a note to an order (admin only)' do
      tags 'Orders'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      produces 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      let(:current_user) { admin }
      let(:body) { { note: '  Call first ' } }

      response '201', 'added' do
        schema envelope({ event: ref('OrderEvent') })
        run_test! do
          expect(history.last).to have_attributes(event: 'note', actor: admin, details: { 'note' => 'Call first' })
        end
      end

      { 'an empty note' => ' ', 'a note that is too long' => 'a' * 2001 }.each do |description, note|
        response '422', description do
          let(:body) { { note: note } }

          schema ref('ErrorResponse')
          run_test! { expect(history.pluck(:event)).to eq(['order_placed']) }
        end
      end

      response '403', 'a customer' do
        let(:current_user) { customer }

        schema ref('ErrorResponse')
        run_test!
      end

      response '404', 'no such order' do
        let(:order_id) { 0 }

        schema ref('ErrorResponse')
        run_test!
      end
    end
  end

  it 'records the whole life of an order, and who did what' do
    pay('stripe')
    as(admin, :post, "/orders/#{order.id}/confirm")
    as(admin, :post, "/orders/#{order.id}/ship", { tracking_number: 'TRK1', carrier: 'UPS' })
    as(admin, :post, "/orders/#{order.id}/deliver")
    items = [{ order_item_id: order.order_items.sole.id, quantity: 1 }]
    return_id = as(customer, :post, '/returns',
                   { order_id: order.id, reason: 'Two sizes too small', return_items: items })['id']
    as(admin, :patch, "/returns/#{return_id}/approve")
    as(admin, :patch, "/returns/#{return_id}/complete")

    expect(history.pluck(:event, :actor_id)).to eq(
      [['order_placed', nil], ['payment_started', customer.id], ['payment_completed', customer.id],
       ['order_confirmed', admin.id], ['order_shipped', admin.id], ['order_delivered', admin.id],
       ['return_requested', customer.id], ['return_approved', admin.id], ['return_completed', admin.id],
       ['refund_succeeded', admin.id]]
    )
    expect(history.find_by(event: 'order_shipped').details).to eq('tracking_number' => 'TRK1', 'carrier' => 'UPS')
    expect(history.find_by(event: 'payment_completed').details).to include('amount' => '200.0', 'currency' => 'USD')
  end

  it 'records a cancellation with its reason, and the payment it withdraws' do
    pay('cash_on_delivery')
    as(admin, :post, "/orders/#{order.id}/cancel", { reason: 'Out of stock' })

    expect(history.pluck(:event).last(2)).to contain_exactly('order_cancelled', 'payment_cancelled')
    expect(history.find_by(event: 'order_cancelled')).to have_attributes(from_state: 'pending',
                                                                         details: { 'reason' => 'Out of stock' })
  end

  it 'records a refund that fails after it went through, but no second payment' do
    pay('stripe')
    paid = order.payments.sole
    refund = Payments::RefundService.record(payment: paid, amount: 50, key: 'a', reason: 'Late', requested_by: admin)
    Payments::RefundService.settle(refund, { status: 'succeeded' })
    Payments::RefundService.settle(refund, { status: 'failed', error: 'Account closed' })

    expect(paid.reload).to be_completed
    expect(history.pluck(:event)).to eq(%w[order_placed payment_started payment_completed refund_succeeded
                                           refund_failed])
    expect(order.events.for_customer.pluck(:event)).not_to include('refund_failed')
  end

  it 'records nothing when the change is rolled back' do
    order
    Order.transaction do
      order.update!(status: 'confirmed')
      raise ActiveRecord::Rollback
    end

    expect(history.pluck(:event)).to eq(['order_placed'])
  end

  it 'cannot be rewritten, and goes away with its order' do
    expect { history.first.update!(event: 'note') }.to raise_error(ActiveRecord::ReadOnlyRecord)
    expect { order.destroy! }.to change(OrderEvent, :count).to(0)
  end

  it 'keeps the history when the account of an admin is deleted' do
    as(admin, :post, "/orders/#{order.id}/confirm")
    admin.destroy!

    expect(history.last).to have_attributes(event: 'order_confirmed', actor_id: nil)
  end
end
