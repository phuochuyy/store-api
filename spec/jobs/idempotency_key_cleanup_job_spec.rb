require 'rails_helper'

RSpec.describe IdempotencyKeyCleanupJob do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }

  def claim(key)
    IdempotencyKey.claim(user: user, key: key, request_digest: 'digest')
  end

  it 'deletes the keys past their 24 hours only' do
    claim('old')
    travel_to(23.hours.from_now) { claim('recent') }

    travel_to(25.hours.from_now) { described_class.perform_now }

    expect(IdempotencyKey.pluck(:key)).to eq(['recent'])
  end

  it 'lets an expired key be claimed again before the job has run' do
    claim('key')
    expect(claim('key')).to be_nil

    travel_to(25.hours.from_now) { expect(claim('key')).to be_a(IdempotencyKey) }
  end
end
