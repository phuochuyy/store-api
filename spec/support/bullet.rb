# Bullet only watches web requests by itself. Wrapping every example also covers services,
# models and jobs. config/environments/test.rb makes a detection raise, so the example fails.
RSpec.configure do |config|
  config.before do
    Bullet.start_request
  end

  config.after do
    Bullet.perform_out_of_channel_notifications if Bullet.notification?
    Bullet.end_request
  end
end
