# frozen_string_literal: true

# Rate limiting configuration using Rack::Attack
# See: https://github.com/rack/rack-attack

class Rack::Attack
  # Specs send more requests than anybody may. spec/requests/rate_limits_spec.rb turns it on.
  self.enabled = !Rails.env.test?

  # Configure cache store (use Redis in production, memory in development)
  if Rails.env.production?
    self.cache.store = ActiveSupport::Cache::RedisCacheStore.new(
      url: ENV.fetch('REDIS_URL', 'redis://localhost:6379/1'),
      namespace: 'rack_attack'
    )
  else
    self.cache.store = ActiveSupport::Cache::MemoryStore.new
  end

  # Enable logging
  ActiveSupport::Notifications.subscribe('rack.attack') do |_name, _start, _finish, _request_id, payload|
    req = payload.is_a?(Hash) ? payload[:request] : payload
    if req.respond_to?(:env) && req.respond_to?(:path)
      Rails.logger.warn "[Rack::Attack] #{req.env['rack.attack.match_type']} #{req.path}"
    end
  end

  # Not throttled: a gateway sends every event from a few addresses, and a refused one delays a payment.
  # The events are signed instead.
  webhooks = '/api/v1/payments/webhooks/'

  # Counted apart, below: someone typing in the search box would use up the requests they need to check out.
  suggestions = '/api/v1/products/suggestions'

  # Rails also takes a format at the end, such as /api/v1/auth/login.json.
  post_to = ->(req, path) { req.post? && req.path.sub(/\.[^.\/]*\z/, '') == path }

  # From JSON, a form or the query, like the controller. Nil when it cannot be read: Rails then answers 400.
  email_in = lambda do |req|
    ActionDispatch::Request.new(req.env).params['email'].to_s.downcase.gsub(/\s+/, '').presence
  rescue ActionController::BadRequest, ActionDispatch::Http::Parameters::ParseError,
         ActionDispatch::Http::MimeNegotiation::InvalidType
    nil
  end

  # Throttle all requests by IP (60 requests per minute)
  throttle('req/ip', limit: 60, period: 1.minute) do |req|
    req.ip unless req.path.start_with?('/api/v1/health', '/metrics', webhooks, suggestions)
  end

  # Throttle search suggestions by IP (180 requests per minute, one for each letter typed)
  throttle('suggestions/ip', limit: 180, period: 1.minute) do |req|
    req.ip if req.path.start_with?(suggestions)
  end

  # Throttle login attempts by IP (5 attempts per 20 seconds)
  throttle('logins/ip', limit: 5, period: 20.seconds) do |req|
    req.ip if post_to.call(req, '/api/v1/auth/login')
  end

  # Throttle login attempts by email (5 attempts per 20 seconds)
  throttle('logins/email', limit: 5, period: 20.seconds) do |req|
    email_in.call(req) if post_to.call(req, '/api/v1/auth/login')
  end

  # Throttle registration attempts by IP (3 attempts per hour)
  throttle('registrations/ip', limit: 3, period: 1.hour) do |req|
    req.ip if post_to.call(req, '/api/v1/auth/register')
  end

  # Throttle password reset attempts by IP (5 attempts per hour)
  throttle('password_resets/ip', limit: 5, period: 1.hour) do |req|
    req.ip if post_to.call(req, '/api/v1/auth/password/reset')
  end

  # Throttle API requests by IP (100 requests per minute)
  throttle('api/ip', limit: 100, period: 1.minute) do |req|
    if req.path.start_with?('/api/v1/') && !req.path.start_with?(webhooks, suggestions)
      req.ip
    end
  end

  # Block suspicious requests
  blocklist('block bad actors') do |req|
    # Block requests from known bad IPs (configure in environment)
    blocked_ips = ENV.fetch('BLOCKED_IPS', '').split(',').map(&:strip)
    blocked_ips.include?(req.ip)
  end

  # Safelist health check endpoint
  safelist('allow health check') do |req|
    req.path == '/api/v1/health' || req.path == '/up'
  end

  # Custom response for throttled requests
  self.throttled_responder = lambda do |request|
    match_data = request.env['rack.attack.match_data']
    now = match_data[:epoch_time]

    headers = {
      'X-RateLimit-Limit' => match_data[:limit].to_s,
      'X-RateLimit-Remaining' => '0',
      'X-RateLimit-Reset' => (now + (match_data[:period] - now % match_data[:period])).to_s,
      'Content-Type' => 'application/json'
    }

    [
      429,
      headers,
      [
        {
          success: false,
          message: 'Too many requests. Please try again later.',
          retry_after: match_data[:period]
        }.to_json
      ]
    ]
  end

  # Custom response for blocked requests
  self.blocklisted_responder = lambda do |_request|
    [
      403,
      { 'Content-Type' => 'application/json' },
      [
        {
          success: false,
          message: 'Access denied'
        }.to_json
      ]
    ]
  end
end

