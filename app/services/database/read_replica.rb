module Database
  # Reads from the copy of the database, when there is one (DATABASE_REPLICA_HOST) and it keeps up.
  #
  # The copy is a moment behind, so only use it for what may be: never for a cart, an order, a payment or a token.
  module ReadReplica
    MAX_LAG = 5 # seconds
    CHECK_EVERY = 5 # seconds

    # Seconds behind the primary, or null when nothing comes in from it. The time of the last change says nothing
    # by itself: on a quiet day it is long ago.
    LAG = <<~SQL.squish.freeze
      SELECT CASE
        WHEN NOT pg_is_in_recovery() THEN 0
        WHEN NOT EXISTS (SELECT 1 FROM pg_stat_wal_receiver) THEN NULL
        WHEN pg_last_wal_receive_lsn() = pg_last_wal_replay_lsn() THEN 0
        ELSE EXTRACT(EPOCH FROM now() - pg_last_xact_replay_timestamp())
      END
    SQL

    class << self
      def configured?
        ENV['DATABASE_REPLICA_HOST'].present?
      end

      # Runs the block on the replica, or on the primary when the replica cannot be used. Writing raises
      # ActiveRecord::ReadOnlyError on both, so that such a mistake does not wait for production to show.
      def read(&)
        return ActiveRecord::Base.while_preventing_writes(&) unless usable?

        begin
          ActiveRecord::Base.connected_to(role: :reading, &)
        rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed
          remember(false) # this request fails; the next ones use the primary
          raise
        end
      end

      def usable?
        return false unless configured?

        if @checked_at.nil? || now - @checked_at >= CHECK_EVERY
          @checked_at = now # first, so that other threads do not wait for a replica that is down
          remember(keeps_up?)
        end
        @usable
      end

      def forget
        @checked_at = @usable = nil
      end

      private

      def keeps_up?
        lag = ActiveRecord::Base.connected_to(role: :reading) do
          # ApplicationRecord, not Base: in development it is loaded here at the latest, and defines the connection.
          ApplicationRecord.with_connection { |connection| connection.select_value(LAG) }
        end
        lag.present? && lag <= MAX_LAG
      rescue ActiveRecord::ActiveRecordError => e
        Rails.logger.warn("[replica] #{e.class}: #{e.message}")
        false
      end

      def remember(usable)
        unless usable == @usable
          Rails.logger.warn("[replica] #{usable ? 'Reading from the replica' : 'Not usable, reading from the primary'}")
        end
        @usable = usable
      end

      def now
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end
  end
end
