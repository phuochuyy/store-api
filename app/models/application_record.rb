class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  connects_to database: { writing: :primary, reading: :primary_replica } if Database::ReadReplica.configured?

  # Transactions that take the same turn go one after the other: this waits for the one that has it to end. For
  # checks across rows, where there is no single row to lock.
  def self.take_turn(name)
    with_connection do |connection|
      connection.execute("SELECT pg_advisory_xact_lock(hashtext(#{connection.quote("#{table_name}.#{name}")}))")
    end
  end
end
