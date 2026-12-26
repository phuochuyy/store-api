require 'rails_helper'

# The outbox: nothing that happened is forgotten, and nobody is told twice.
RSpec.describe DomainEvent do
  include ActiveSupport::Testing::TimeHelpers
  include JobHelper

  let(:listener) { class_double(Notifications::OrderUpdates, handle: nil) }
  let(:handled) { [] }

  before do
    stub_const('TestListener', listener)
    allow(listener).to receive(:handle) { |event| handled << event.payload['number'] }
    allow(Rails.configuration.x).to receive(:domain_event_subscribers)
      .and_return({ 'order_placed' => ['TestListener'] })
  end

  def publish(number, name: 'order_placed')
    described_class.publish(name, { number: number })
  end

  it 'is passed on, once and in order' do
    3.times { |number| publish(number) }
    expect(handled).to be_empty

    run_jobs
    RelayDomainEventsJob.perform_now
    run_jobs
    expect(handled).to eq([0, 1, 2])
    expect(described_class.waiting).to be_empty
  end

  it 'leaves no trace when the change is undone' do
    described_class.transaction(requires_new: true) do
      publish(1)
      raise ActiveRecord::Rollback
    end

    expect(described_class.count).to eq(0)
    expect(enqueued_jobs).to be_empty
  end

  it 'refuses a name that nobody declared' do
    expect { publish(1, name: 'order_plcaed') }.to raise_error(KeyError)
  end

  it 'stays when the jobs cannot be queued' do
    publish(1)
    allow(DeliverDomainEventJob).to receive(:perform_later).and_raise(RedisClient::CannotConnectError)

    expect { RelayDomainEventsJob.perform_now }.to raise_error(RedisClient::CannotConnectError)
    expect(described_class.waiting.count).to eq(1)
  end

  it 'comes back to a listener that failed, and not to one that is done' do
    publish(1)
    event = described_class.sole
    allow(listener).to receive(:handle).and_raise('down')
    expect { DeliverDomainEventJob.perform_now('TestListener', event) }.to raise_error('down')
    expect(DomainEventDelivery.count).to eq(0)

    allow(listener).to receive(:handle) { handled << 1 }
    2.times { DeliverDomainEventJob.perform_now('TestListener', event) }
    expect(handled).to eq([1])
  end

  it 'gives its jobs the id of the request it comes from' do
    Logs::Context.set(request_id: 'abc') { publish(1) }
    seen = nil
    allow(DeliverDomainEventJob).to receive(:perform_later) { seen = Logs.request_id }
    RelayDomainEventsJob.perform_now

    expect(seen).to eq('abc')
  end

  it 'is deleted after 30 days, but never before it was passed on' do
    travel(-31.days) { 2.times { |number| publish(number) } }
    described_class.first.update!(published_at: 31.days.ago)
    DomainEventCleanupJob.perform_now

    expect(described_class.sole.payload).to eq('number' => 1)
  end

  # Two relays at the same moment, with real connections.
  it 'is not passed on twice by two relays', :concurrency do
    20.times { |number| publish(number) }
    queued = Queue.new
    allow(DeliverDomainEventJob).to receive(:perform_later) do |_, event|
      sleep 0.005
      queued << event.id
    end
    Array.new(2) { Thread.new { described_class.connection_pool.with_connection { described_class.relay(10) } } }
         .each(&:join)

    ids = Array.new(queued.size) { queued.pop }
    expect(ids).to match_array(described_class.ids)
  end
end
