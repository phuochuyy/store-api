module Metrics
  # What is only looked up when Prometheus asks: threads, connections, jobs, and the counts kept in Redis.
  class Snapshot
    def registry
      @registry = Prometheus::Client::Registry.new
      web_server
      database
      outbox
      gauge(:redis_up, 'Whether Redis answers. The jobs and shop events need it', from_redis ? 1 : 0)
      @registry
    end

    private

    def web_server
      stats = puma_stats
      return unless stats

      gauge(:puma_threads_max, 'Requests that can be handled at once', stats[:max_threads])
      gauge(:puma_threads_busy, 'Threads handling a request', stats[:busy_threads] - stats[:backlog])
      gauge(:puma_requests_waiting, 'Requests waiting for a thread', stats[:backlog])
    end

    # Puma has no way to ask whether it is running, which it is not in a console or a spec.
    def puma_stats
      Puma.stats_hash
    rescue NameError
      nil
    end

    def database
      ActiveRecord::Base.connection_handler.each_connection_pool do |pool|
        stat = pool.stat
        labels = { role: pool.role }
        gauge(:database_connections_max, 'Size of the connection pool', stat[:size], labels)
        gauge(:database_connections_busy, 'Connections in use', stat[:busy], labels)
        gauge(:database_threads_waiting, 'Threads waiting for a connection', stat[:waiting], labels)
      end
      return unless Database::ReadReplica.configured?

      gauge(:database_replica_used, 'Whether the catalog is read from the replica',
            Database::ReadReplica.usable? ? 1 : 0)
    end

    def outbox
      oldest = DomainEvent.unhandled.minimum(:created_at)
      gauge(:domain_events_waiting_seconds, 'How long the oldest domain event has waited for a listener to handle it',
            oldest ? Time.current - oldest : 0)
    rescue ActiveRecord::ActiveRecordError => e
      Rails.logger.warn("[metrics] #{e.class}: #{e.message}")
    end

    def from_redis
      jobs
      ShopEvents.totals.each do |event, total|
        counter(:shop_events_total, 'Orders, payments, refunds and returns, by what happened', total, event: event)
      end
      true
    rescue RedisClient::Error, ConnectionPool::Error => e
      Rails.logger.warn("[metrics] #{e.class}: #{e.message}")
      false
    end

    def jobs
      stats = Sidekiq::Stats.new
      counter(:sidekiq_jobs_processed_total, 'Jobs run, those that failed included', stats.processed)
      counter(:sidekiq_jobs_failed_total, 'Runs that failed', stats.failed)
      gauge(:sidekiq_processes, 'Running Sidekiq processes', stats.processes_size)
      gauge(:sidekiq_jobs_retrying, 'Jobs that failed and will run again', stats.retry_size)
      gauge(:sidekiq_jobs_dead, 'Jobs given up on', stats.dead_size)

      Sidekiq::Queue.all.each do |queue| # rubocop:disable Rails/FindEach -- not a model
        gauge(:sidekiq_queue_size, 'Jobs waiting', queue.size, queue: queue.name)
        gauge(:sidekiq_queue_latency_seconds, 'How long the oldest job has waited', queue.latency, queue: queue.name)
      end
    end

    def gauge(name, docstring, value, labels = {})
      metric(:gauge, name, docstring, labels).set(value, labels: labels)
    end

    def counter(name, docstring, total, labels = {})
      metric(:counter, name, docstring, labels).increment(by: total, labels: labels)
    end

    def metric(type, name, docstring, labels)
      @registry.get(name) || @registry.public_send(type, name, docstring: docstring, labels: labels.keys)
    end
  end
end
