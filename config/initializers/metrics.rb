# See lib/metrics.
ActiveSupport::Notifications.subscribe('process_action.action_controller') do |event|
  Metrics::Requests.record(event)
end

ActiveSupport::Notifications.subscribe('throttle.rack_attack') do |event|
  Metrics::Requests.record_throttled(event.payload[:request].env['rack.attack.matched'])
end
