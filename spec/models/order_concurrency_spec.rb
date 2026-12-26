require 'rails_helper'

# The same request about one order sent several times at the same moment. Each thread loads its record
# first, so every one of them sees the state before the others changed it.
RSpec.describe 'Orders under concurrent requests', :concurrency do
  let(:customer) { create(:user) }
  let(:admin) { create(:user, :admin) }
  let(:product) { create(:product, price: 100.00, stock_quantity: 5) }
  let!(:order) do
    Orders::OrderCreationService.create_order(
      { customer_name: 'Jane Doe', customer_email: 'jane@example.com', customer_phone: '0900000000',
        user_id: customer.id },
      [{ product_id: product.id, quantity: 2 }]
    ).fetch(:order)
  end

  def together(model_class, id, threads: 4)
    barrier = Concurrent::CyclicBarrier.new(threads)
    Array.new(threads) do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          record = model_class.find(id)
          barrier.wait
          yield(record)[:success]
        end
      end
    end.map(&:value)
  end

  it 'cancels once and restocks once' do
    results = together(Order, order.id) { |loaded| Orders::OrderCancellationService.cancel_order(loaded, admin) }

    expect(results.count(true)).to eq(1)
    expect(product.reload.stock_quantity).to eq(5)
  end

  it 'completes a return once and restocks once' do
    order.update!(status: 'delivered', delivered_at: Time.current)
    items = [{ order_item_id: order.order_items.sole.id, quantity: 2 }]
    request = Returns::ReturnProcessingService.create_return_request(order, customer, items, reason: 'Arrived broken')
                                              .fetch(:return_request)
    request.update!(status: 'approved')
    results = together(ReturnRequest, request.id) { |loaded| Returns::ReturnProcessingService.process_return(loaded) }

    expect(results.count(true)).to eq(1)
    expect(product.reload.stock_quantity).to eq(5)
  end

  it 'charges once' do
    method = create(:payment_method, gateway_type: 'stripe')
    together(Order, order.id) do |loaded|
      Payments::PaymentProcessingCoreService.process_payment(order: loaded, payment_method: method)
    end

    expect(order.payments.sole.status).to eq('completed')
    expect(order.reload.payment_status).to eq('paid')
  end
end
