require 'rails_helper'

# Refunds of one payment sent at the same moment. Each thread loads the payment first, so every one of
# them sees the whole amount as still refundable.
RSpec.describe 'Refunds under concurrent requests', :concurrency do
  let(:threads) { 5 }
  let(:payment) { create(:payment, :completed, amount: 100.00) }

  def refund_concurrently(keys)
    barrier = Concurrent::CyclicBarrier.new(keys.size)
    id = payment.id

    keys.map do |key|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          loaded = Payment.find(id)
          barrier.wait
          Payments::RefundService.refund(payment: loaded, amount: 40.to_d, key: key)[:success]
        end
      end
    end.map(&:value)
  end

  it 'never gives back more than was paid' do
    results = refund_concurrently(Array.new(threads) { |i| "key-#{i}" })

    expect(results.count(true)).to eq(2)
    expect(payment.refunds.succeeded.sum(:amount)).to eq(80)
    expect(payment.reload.status).to eq('partially_refunded')
  end

  it 'refunds once when the same request arrives several times' do
    results = refund_concurrently(Array.new(threads) { 'same-key' })

    expect(results).to all(be true)
    expect(payment.refunds.sole).to have_attributes(amount: 40, status: 'succeeded')
  end
end
