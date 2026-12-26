module Metrics
  # What happens in the shop: orders placed, payments that fail. Counted in Redis, because many of these happen in
  # Sidekiq, which has no address for Prometheus to ask.
  module ShopEvents
    KEY = 'metrics:shop_events'.freeze

    module_function

    # A count is never worth failing an order for.
    def record(event)
      Sidekiq.redis { |redis| redis.call('HINCRBY', KEY, event, 1) }
    rescue RedisClient::Error, ConnectionPool::Error => e
      Rails.logger.warn("[metrics] #{event} was not counted (#{e.class}: #{e.message})")
    end

    # Zeros included: Prometheus only sees an increase of what was there before.
    def totals
      found = Sidekiq.redis { |redis| redis.call('HGETALL', KEY) }.to_h.transform_values(&:to_i)
      OrderEvent.events.keys.index_with(0).merge(found)
    end
  end
end
