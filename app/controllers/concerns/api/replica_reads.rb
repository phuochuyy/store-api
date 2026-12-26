# frozen_string_literal: true

module Api
  # Sends the reads of an action to the replica of the database (Database::ReadReplica):
  #
  #   reads_from_replica only: %i[index show]
  #
  # Declare it after what identifies the user and before what loads records: tokens are always checked on the
  # primary. Admins read from the primary as well, to see what they just saved, except with `admins: true`.
  module ReplicaReads
    extend ActiveSupport::Concern

    class_methods do
      def reads_from_replica(admins: false, **)
        around_action(**) do |_controller, action|
          if current_user&.admin? && !admins
            action.call
          else
            Database::ReadReplica.read { action.call }
          end
        end
      end
    end
  end
end
