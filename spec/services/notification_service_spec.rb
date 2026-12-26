require 'rails_helper'

# Ordering works without the notification service, and nobody misses anything.
RSpec.describe Notifications::Service do
  include ActiveSupport::Testing::TimeHelpers
  include NotificationServiceHelper

  let(:events_url) { "#{NotificationServiceHelper::URL}/events" }
  let(:event) { DomainEvent.sole }

  before { DomainEvent.publish('order_paid', { order: { id: 1 } }) }

  def deliver
    DeliverDomainEventJob.perform_now(described_class.name, event)
  end

  { 'is off' => ->(stub) { stub.to_raise(Errno::ECONNREFUSED) },
    'does not answer' => ->(stub) { stub.to_timeout },
    'has no database' => ->(stub) { stub.to_return(status: 503) } }.each do |problem, answer|
    it "sends the event again a minute later while it #{problem}" do
      answer.call(stub_request(:post, events_url))
      clear_enqueued_jobs
      freeze_time { 50.times { deliver } }

      expect(enqueued_jobs.size).to eq(50)
      expect(enqueued_jobs.last['scheduled_at'].to_time - Time.current).to be_between(50, 80)
      expect(DomainEvent.unhandled).to eq([event])

      stub_request(:post, events_url).to_return(status: 204)
      perform_enqueued_jobs(at: 2.minutes.from_now)
      expect(DomainEvent.unhandled).to be_empty
    end
  end

  it 'leaves an event that the service refuses to Sidekiq, which reports it' do
    [500, 401, 422].each do |status|
      stub_request(:post, events_url).to_return(status: status, body: '{}')

      expect { deliver }.to raise_error(described_class::Refused)
    end
    expect(DomainEvent.unhandled).to eq([event])
  end

  it 'needs a token in production' do
    allow(Rails.env).to receive(:local?).and_return(false)

    expect { described_class.call(:get, '/') }.to raise_error(described_class::Refused, /NOTIFICATIONS_TOKEN/)
  end

  it 'has an example in the contract for every event it hears of' do
    names = Rails.configuration.x.domain_event_subscribers.select { |_, who| who.include?(described_class.name) }.keys

    expect(NotificationServiceHelper::EVENTS.keys).to match_array(names)
  end
end
