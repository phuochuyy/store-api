require 'rails_helper'

RSpec.describe Auth::Jwt::RevokedTokens do
  let(:client) { described_class.send(:client) }
  let(:payload) { { 'jti' => SecureRandom.uuid, 'exp' => 1.hour.from_now.to_i, 'email' => 'someone@example.com' } }

  it 'knows the tokens that were revoked' do
    expect(described_class.include?(payload['jti'])).to be(false)
    expect(described_class.add(payload)).to be(true)
    expect(described_class.include?(payload['jti'])).to be(true)
    expect(described_class.include?(SecureRandom.uuid)).to be(false)
  end

  it 'says whether a token was revoked before' do
    described_class.add(payload)

    expect(described_class.add(payload)).to be(false)
  end

  it 'keeps nothing of the token but its id and when it can be forgotten' do
    described_class.add(payload)

    row = client.get_item(table_name: described_class::TABLE, key: { jti: payload['jti'] }).item
    expect(row).to eq('jti' => payload['jti'], 'expires_at' => payload['exp'])
  end

  # Without it, a token could be accepted just after it was revoked.
  it 'reads what was written last' do
    allow(client).to receive(:get_item).and_call_original
    described_class.include?('one')

    expect(client).to have_received(:get_item).with(hash_including(consistent_read: true))
  end

  it 'lets DynamoDB delete the tokens that expired' do
    ttl = client.describe_time_to_live(table_name: described_class::TABLE).time_to_live_description
    expect(ttl.to_h).to eq(time_to_live_status: 'ENABLED', attribute_name: 'expires_at')
  end

  it 'can create the table again' do
    described_class.add(payload)
    described_class.create_table

    expect(described_class.include?(payload['jti'])).to be(true)
  end

  it 'answers nothing when DynamoDB does not' do
    turn_off_dynamodb

    expect { described_class.include?('one') }.to raise_error(described_class::Unavailable, /ECONNREFUSED|refused/)
    expect { described_class.add(payload) }.to raise_error(described_class::Unavailable)
  end
end
