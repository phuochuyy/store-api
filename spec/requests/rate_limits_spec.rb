require 'rails_helper'

RSpec.describe 'Rate limits', type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:json) { { 'Content-Type' => 'application/json' } }

  around do |example|
    store = Rack::Attack.cache.store
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    Rack::Attack.enabled = true
    # A limit counts from the start of its period: none may start during an example.
    travel_to(Time.zone.at(1_800_000_000)) { example.run }
  ensure
    Rack::Attack.enabled = false
    Rack::Attack.cache.store = store
  end

  # The statuses of +times+ requests, each from another address unless +from+ says which.
  def statuses(path, body, times:, from: nil, headers: json)
    Array.new(times) do |n|
      post path, params: body, headers: headers.merge('REMOTE_ADDR' => from || "9.9.9.#{n}")
      response.status
    end
  end

  it 'lets nobody guess the password of one account from many addresses, however they send it' do
    form = { 'Content-Type' => 'application/x-www-form-urlencoded' }
    sent = [
      ['/api/v1/auth/login', '{"email":"one@example.com","password":"x"}', json],
      ['/api/v1/auth/login', 'email=two@example.com&password=x', form],
      ['/api/v1/auth/login?email=three@example.com', '{"password":"x"}', json],
      ['/api/v1/auth/login.json', '{"email":"four@example.com","password":"x"}', json]
    ]

    sent.each do |path, body, headers|
      expect(statuses(path, body, times: 6, headers: headers)).to eq(([401] * 5) + [429]), "#{path} #{body}"
    end
  end

  it 'counts the same address written differently as one' do
    emails = ['a@example.com', 'A@Example.com', ' a@example.com']
    bodies = emails.map { |email| { email: email, password: 'x' }.to_json }

    expect(bodies.flat_map { |body| statuses('/api/v1/auth/login', body, times: 2) }.last).to eq(429)
  end

  it 'limits sign-ins from one address' do
    accounts = Array.new(6) { |n| { email: "#{n}@example.com", password: 'x' }.to_json }

    expect(accounts.flat_map { |body| statuses('/api/v1/auth/login.json', body, times: 1, from: '7.7.7.7') })
      .to eq(([401] * 5) + [429])
  end

  it 'limits password resets from one address' do
    body = { email: 'nobody@example.com' }.to_json

    expect(statuses('/api/v1/auth/password/reset', body, times: 6, from: '7.7.7.7')).to eq(([200] * 5) + [429])
  end

  # Finding the email address must not fail before Rails has a chance to answer.
  it 'leaves requests that cannot be read to Rails' do
    multipart = { 'Content-Type' => 'multipart/form-data; boundary=x' }
    form = { 'Content-Type' => 'application/x-www-form-urlencoded' }
    show_exceptions = Rails.application.env_config['action_dispatch.show_exceptions']
    Rails.application.env_config['action_dispatch.show_exceptions'] = :all

    [['{', json], ['email=%ff', form], ['zzz', multipart]].each do |body, headers|
      expect(statuses('/api/v1/auth/login', body, times: 1, headers: headers)).to eq([400]), body
    end
  ensure
    Rails.application.env_config['action_dispatch.show_exceptions'] = show_exceptions
  end
end
