# What people are told when something happens in the store. The customer of the contract is user 3, and the
# administrators are 1 (Ann, who does things) and 2.
RSpec.describe 'Events', type: :request do
  def emails
    perform_enqueued_jobs
    ActionMailer::Base.deliveries
  end

  def text(email = emails.sole) = email.text_part.body.decoded
  def html(email = emails.sole) = email.html_part.body.decoded
  def told(user_id) = Notification.where(user_id: user_id).map { |one| [one.notification_type, one.message] }

  Contract::EVENTS.each_key do |name|
    it "understands #{name}" do
      expect { send_event(name) }.to change(Notification, :count)

      expect(response).to have_http_status(:no_content)
      expect(Event.sole).to have_attributes(name: name, request_id: 'request-1')
    end
  end

  it 'knows no event that is not in the contract' do
    expect(Announcer.public_instance_methods(false).map(&:to_s)).to match_array(Contract::EVENTS.keys)

    %w[instance_eval notify order_lost].each do |name|
      post '/events', params: { name: name, uuid: SecureRandom.uuid, payload: {} }, as: :json, headers: auth
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  it 'only listens to the store' do
    [{}, { 'Authorization' => 'Bearer wrong' }].each do |headers|
      post '/events', params: {}, as: :json, headers: headers
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'an event that arrives again' do
    it 'is told once' do
      uuid = SecureRandom.uuid
      2.times { send_event('order_paid', uuid: uuid) }

      expect(response).to have_http_status(:no_content)
      expect(Notification.count).to eq(1)
      expect(emails.size).to eq(1)
    end

    # With the real queue, which is in the same database.
    it 'starts over when it failed half way, and leaves no email behind' do
      allow(EmailJob).to receive(:queue_adapter).and_return(ActiveJob::QueueAdapters::SolidQueueAdapter.new)
      uuid = SecureRandom.uuid
      failing = true
      allow(Notification).to receive(:create!).and_wrap_original do |original, **attributes|
        raise ActiveRecord::StatementInvalid if failing && attributes[:user_id] == 2

        original.call(**attributes)
      end

      expect { send_event('order_shipped', uuid: uuid) }.to raise_error(ActiveRecord::StatementInvalid)
      expect([Event.count, Notification.count, SolidQueue::Job.count]).to eq([0, 0, 0])

      failing = false
      send_event('order_shipped', uuid: uuid)
      expect([Event.count, Notification.count, SolidQueue::Job.count]).to eq([1, 2, 1])
    end
  end

  it 'asks the store to wait while the database is down' do
    allow(Event).to receive(:receive).and_raise(ActiveRecord::ConnectionNotEstablished)
    send_event('order_paid')

    expect(response).to have_http_status(:service_unavailable)
  end

  describe 'an order that is placed' do
    it 'sends the items, the amounts and the address' do
      send_event('order_placed')

      expect(emails.sole).to have_attributes(to: ['jane@example.com'], subject: 'Order #7 received - Store API')
      [text, html].each do |body|
        expect(body).to include('Shirt - Large', '100.00 USD', '-10.00 USD', '110.00 USD', '1 Main St',
                                'Austin, TX 73301')
      end
      expect(Notification.sole).to have_attributes(user_id: 3, notification_type: 'order_placed',
                                                   metadata: { 'order_id' => 7 })
    end

    it 'only sends an email to somebody without an account' do
      send_event('order_placed', { order: { user_id: nil, shipping_address: [] } })

      expect(text).to include('2 x Shirt - Large: 100.00 USD', 'Total: 110.00 USD')
      expect(text).not_to include('We will ship it to')
      expect(Notification.count).to eq(0)
    end

    it 'escapes what the customer typed' do
      send_event('order_placed', { order: { customer_name: '<b>Jane</b>' } })

      expect(html).to include('&lt;b&gt;Jane&lt;/b&gt;')
      expect(text).to include('<b>Jane</b>')
    end
  end

  it 'confirms an order in the app only, and does not tell the administrator who did it' do
    send_event('order_confirmed')

    expect(emails).to be_empty
    expect(told(3)).to eq([['order_confirmed', 'Your order #7 has been confirmed and is being processed.']])
    expect(told(2)).to eq([['order_confirmed_admin', 'Order #7 has been confirmed by Ann.']])
    expect(told(1)).to be_empty
  end

  it 'sends the tracking number and a link to the store when an order ships' do
    send_event('order_shipped')

    expect(text).to include('Tracking number: TRK1', 'Carrier: UPS', 'http://localhost:3000/track/TRK1')
    expect(html).to include('href="http://localhost:3000/track/TRK1"')
  end

  it 'gives the reason of a cancellation' do
    send_event('order_cancelled')

    expect(text).to include('Your order #7 has been cancelled. Reason: Out of stock')
    expect(told(2)).to eq([['order_cancelled_admin', 'Order #7 has been cancelled by Ann. Reason: Out of stock']])
  end

  it 'does not bother the administrators with orders that expired' do
    send_event('order_cancelled', { by: nil })

    expect(Notification.pluck(:user_id)).to eq([3])
  end

  it 'says how much was paid or refunded' do
    send_event('order_paid')
    send_event('refund_succeeded')

    expect(emails.map { |email| text(email) })
      .to match([/your payment of 110.00 USD/, /We refunded 40.00 USD for order #7/])
  end

  it 'tells the administrators, not the customer, when a refund fails' do
    send_event('refund_failed')

    expect(emails).to be_empty
    expect(Notification.pluck(:user_id)).to contain_exactly(1, 2)
    expect(told(1).sole.last).to include('The refund of 40.00 USD', 'Reason: Card closed')
  end

  it 'gives the reason when a return is declined' do
    send_event('return_rejected')

    expect(text).to include('We cannot accept your return for order #7. Reason: Worn')
  end

  it 'tells the author what became of a review, and the administrators what runs out' do
    send_event('review_rejected')
    send_event('stock_alert_raised')

    expect(told(3)).to eq([['review_rejected', 'Your review of Shirt was rejected.']])
    expect(told(1)).to eq(told(2)).and match([['stock_alert', /critical stock level \(3 units/]])
    expect(Notification.last).to have_attributes(title: 'Stock Alert: Shirt',
                                                 metadata: a_hash_including('stock_alert_id' => 6, 'threshold' => 5))
  end

  describe 'a cart that was left' do
    it 'is a reminder with what is in it' do
      send_event('cart_left')

      expect(emails.sole).to have_attributes(to: ['jane@example.com'],
                                             subject: 'You left something in your cart - Store API')
      expect([text, html]).to match([/2 x Shirt - Large/, /2 × Shirt - Large/])
      expect(Notification.sole).to have_attributes(user_id: 3, metadata: { 'cart_id' => 11 })
    end

    it 'sends no email to somebody who did not turn them on' do
      send_event('cart_left', { user: { wants_email: false } })

      expect(emails).to be_empty
      expect(Notification.count).to eq(1)
    end

    it 'is not worth a reminder when the event comes hours late' do
      send_event('cart_left', occurred_at: 7.hours.ago)

      expect(response).to have_http_status(:no_content)
      expect(emails).to be_empty
      expect(Notification.count).to eq(0)
    end
  end

  it 'tries an email again when the mail server is down, and logs no address' do
    allow_any_instance_of(Mail::TestMailer).to receive(:deliver!).and_raise(Errno::ECONNREFUSED)
    send_event('order_paid')
    perform_enqueued_jobs(at: Time.current)

    expect(enqueued_jobs.sole['executions']).to eq(1)
    expect(enqueued_jobs.sole['arguments'].to_s).not_to include('Jane', 'jane@example.com')
  end

  it 'forgets events after 30 days' do
    travel(-31.days) { send_event('order_paid') }
    send_event('order_paid')

    expect { Event.old.delete_all }.to change(Event, :count).from(2).to(1)
    expect(Notification.count).to eq(2)
  end
end
