require 'rails_helper'

# A customer who left items in the cart for a day is reminded of them, once.
RSpec.describe AbandonedCartJob do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:customer) { create(:user, preferences: { 'notifications' => { 'email' => true } }) }
  let(:shirt) { create(:product, name: 'Shirt', stock_quantity: 5) }
  let(:large) { create(:product_variant, product: shirt, name: 'Large', stock_quantity: 5) }
  let!(:cart) { create(:cart, user: customer) }

  before do
    cart.add_product(shirt, 2, variant: large)
    ActionMailer::Base.deliveries.clear
  end

  def run(after: 25.hours)
    travel(after) { perform_enqueued_jobs { described_class.perform_now } }
  end

  def emails = ActionMailer::Base.deliveries
  def reminders = Notification.where(notification_type: 'cart_reminder')

  it 'reminds the customer by email and in the app' do
    run

    expect(emails.sole).to have_attributes(to: [customer.email], subject: 'You left something in your cart - Store API')
    expect(emails.sole.text_part.decoded).to include('2 x Shirt - Large')
    expect(emails.sole.html_part.decoded).to include('2 × Shirt - Large')
    expect(reminders.sole).to have_attributes(user: customer, metadata: { 'cart_id' => cart.id })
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

    expect(emails.size).to eq(1)
    expect(reminders.count).to eq(1)
  end

  it 'reminds only in the app when they did not turn emails on' do
    customer.update!(preferences: {})
    run

    expect(emails).to be_empty
    expect(reminders.count).to eq(1)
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
    expect(emails.sole.text_part.decoded).to include('1 x Mug')
    expect(emails.sole.text_part.decoded).not_to include('Shirt')
  end

  it 'sends no email for a cart ordered while the email was queued' do
    travel(25.hours) { described_class.perform_now }
    cart.reload.completed!
    perform_enqueued_jobs

    expect(emails).to be_empty
  end

  it 'goes on with the other carts when one fails, and tries that one again the next day' do
    create(:cart).add_product(shirt)
    failing = true
    allow(CartMailer).to receive(:reminder).and_wrap_original do |original, *args|
      failing ? raise(RedisClient::CannotConnectError) : original.call(*args)
    end
    run
    expect(cart.reload.reminded_at).to be_nil
    expect(reminders.sole.user).not_to eq(customer)

    failing = false
    run(after: 49.hours)
    expect(emails.sole.to).to eq([customer.email])
    expect(reminders.count).to eq(2)
  end
end
