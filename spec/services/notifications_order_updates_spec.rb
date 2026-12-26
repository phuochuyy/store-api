require 'rails_helper'

RSpec.describe Notifications::OrderUpdates do
  it 'has a method for every event it is told of' do
    names = Rails.configuration.x.domain_event_subscribers.select { |_, who| who.include?(described_class.name) }.keys

    expect(names).to all(satisfy { |name| described_class.public_method_defined?(name) })
  end
end
