require 'rails_helper'

# Payments that complete at the same moment, on separate connections.
RSpec.describe 'Concurrent invoices', :concurrency do
  def paid_at_once(payments)
    barrier = Concurrent::CyclicBarrier.new(payments.size)
    payments.map do |payment|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          fresh = Payment.find(payment.id)
          barrier.wait
          fresh.order.with_lock { fresh.reload.update!(status: 'completed') }
        end
      end
    end.each(&:join)
  end

  def open_payment(order, method)
    create(:payment, order: order, payment_method: method, status: 'processing', amount: order.total_amount)
  end

  let(:method) { create(:payment_method, gateway_type: 'stripe') }

  it 'gives every order its own number' do
    orders = Array.new(4) { create(:order, :with_items).tap(&:update_total_amount) }
    paid_at_once(orders.map { |order| open_payment(order, method) })

    expect(Invoice.pluck(:order_id)).to match_array(orders.map(&:id))
    expect(Invoice.all.map(&:number).uniq.size).to eq(4)
  end

  it 'gives an order one invoice, even when two payments complete' do
    order = create(:order, :with_items).tap(&:update_total_amount)
    paid_at_once(Array.new(2) { open_payment(order, method) })

    expect(order.payments.completed.count).to eq(2)
    expect(Invoice.where(order: order).count).to eq(1)
  end
end
