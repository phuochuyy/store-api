require Rails.root.join('services/notifications/contract/shape')

# Stands in for the notification service. What it accepts and answers is in services/notifications/contract, which
# the specs of the service use too.
module NotificationServiceHelper
  include JobHelper

  URL = ENV['NOTIFICATIONS_URL'] = 'http://notifications.test' # not localhost, where a real one may run
  CONTRACT = Rails.root.join('services/notifications/contract')
  EVENTS = JSON.parse(CONTRACT.join('events.json').read)
  ANSWERS = JSON.parse(CONTRACT.join('answers.json').read)

  # Runs the block and the jobs, and returns the events that reached the service because of it.
  def events_sent
    bodies = []
    stub_request(:post, "#{URL}/events").to_return do |request|
      bodies << JSON.parse(request.body)
      { status: 204 }
    end
    run_jobs
    bodies.clear
    yield
    run_jobs
    bodies.each { |event| expect(Shape.differences(event['payload'], EVENTS.fetch(event['name']))).to eq([]) }
  end

  def answer(name)
    ANSWERS.fetch(name).deep_dup
  end
end
