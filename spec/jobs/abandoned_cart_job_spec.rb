require 'rails_helper'

# A customer who left items in the cart for a day is reminded of them, once.
RSpec.describe AbandonedCartJob do
  include ActiveSupport::Testing::TimeHelpers

  let(:customer) { create(:user, preferences: { 'notifications' => { 'email' => true } }) }
  let(:shirt) { create(:product, name: 'Shirt', stock_quantity: 5) }
  let(:large) { create(:product_variant, product: shirt, name: 'Large', stock_quantity: 5) }
  let!(:cart) { create(:cart, user: customer) }

  before do
    cart.add_product(shirt, 2, variant: large)
  end

  def run(after: 25.hours)
    travel(after) { described_class.perform_now }
  end

  def reminders = DomainEvent.where(name: 'cart_left')
  def items = reminders.sole.payload['items']

  it 'publishes who left what' do
    run

    payload = reminders.sole.payload
    expect(payload).to eq(
      'cart_id' => cart.id, 'items' => [{ 'name' => 'Shirt - Large', 'quantity' => 2 }],
      'user' => { 'id' => customer.id, 'name' => customer.name, 'email' => customer.email, 'wants_email' => true }
    )
    expect(Shape.differences(payload, NotificationServiceHelper::EVENTS.fetch('cart_left'))).to eq([])
  end

  it 'keeps the cart for when they come back' do
    run

    expect(customer.reload.cart).to eq(cart)
    expect(cart.reload.total_items).to eq(2)
  end

  it 'reminds them once, even when they change the cart afterwards' do
    run
    travel(26.hours) { cart.reload.add_product(shirt, 1, variant: large) }
    run(after: 3.days)

    expect(reminders.count).to eq(1)
  end

  it 'says when they did not turn emails on' do
    customer.update!(preferences: {})
    run

    expect(reminders.sole.payload['user']).to include('wants_email' => false)
  end

  it 'waits for 24 hours without a change, whatever the change was' do
    travel(20.hours) { cart.cart_items.sole.update!(updated_at: Time.current) } # the total stays the same
    run(after: 43.hours)
    expect(reminders).to be_empty

    run(after: 45.hours)
    expect(reminders.count).to eq(1)
  end

  it 'leaves carts older than a week in peace' do
    run(after: 8.days)

    expect(reminders).to be_empty
  end

  it 'leaves out guests, ordered carts and empty carts' do
    create(:cart, :guest).add_product(shirt)
    create(:cart)
    cart.completed!
    run

    expect(reminders).to be_empty
  end

  it 'lists only what can still be bought, and waits when that is nothing' do
    mug = create(:product, name: 'Mug', stock_quantity: 1)
    cart.add_product(mug)
    large.update!(is_active: false)
    mug.update!(stock_quantity: 0)
    run
    expect(reminders).to be_empty

    mug.update!(stock_quantity: 1)
    run(after: 49.hours)
    expect(items).to eq([{ 'name' => 'Mug', 'quantity' => 1 }])
  end

  it 'goes on with the other carts when one fails, and tries that one again the next day' do
    other = create(:cart).tap { |left| left.add_product(shirt) }
    allow(DomainEvent).to receive(:publish).and_wrap_original do |original, name, payload|
      payload[:cart_id] == cart.id ? raise(ActiveRecord::StatementInvalid) : original.call(name, payload)
    end
    run
    expect(cart.reload.reminded_at).to be_nil
    expect(reminders.sole.payload['cart_id']).to eq(other.id)

    allow(DomainEvent).to receive(:publish).and_call_original
    run(after: 49.hours)
    expect(reminders.count).to eq(2)
  end
end
