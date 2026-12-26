# frozen_string_literal: true

module Notifications
  # The notification service (services/notifications), over HTTP. It keeps what people are told and sends the
  # emails about orders. The store works without it: the domain events wait until it is back.
  class Service
    # The service is off or overloaded.
    class Unavailable < DomainEvent::TryLater; end
    # It answered, but not in a way that waiting will change.
    class Refused < StandardError; end

    Answer = Data.define(:status, :body)

    TIMEOUTS = { open_timeout: 1, read_timeout: 5, write_timeout: 5 }.freeze
    NETWORK_ERRORS = [SystemCallError, SocketError, Timeout::Error, IOError, Net::HTTPBadResponse].freeze
    OFF = [502, 503, 504].freeze
    FOR_CLIENTS = [200, 204, 404, 422].freeze

    class << self
      # The listener for all domain events. The service recognises an event that it gets twice.
      def handle(event)
        answer = call(:post, '/events', request_id: event.request_id, body: {
                        uuid: event.uuid, name: event.name, payload: event.payload, admin_ids: User.admin.ids,
                        occurred_at: event.created_at
                      })
        raise Refused, "#{event.name}: #{answer.body}" unless answer.status == 204
      end

      # @return [Answer] whose status a client may see
      # @raise [Unavailable, Refused]
      def call(verb, path, query: {}, body: nil, request_id: Logs.request_id)
        uri = URI("#{ENV.fetch('NOTIFICATIONS_URL', 'http://localhost:3400')}#{path}")
        uri.query = query.to_query if query.any?
        request = Net::HTTP.const_get(verb.capitalize).new(uri, headers(request_id))
        request.body = body.to_json if body
        read(send_to(uri, request))
      end

      private

      def headers(request_id)
        { 'Authorization' => "Bearer #{token}", 'Content-Type' => 'application/json', 'Accept' => 'application/json',
          'X-Request-ID' => request_id }.compact
      end

      def token
        ENV['NOTIFICATIONS_TOKEN'].presence || (Rails.env.local? && 'development') ||
          raise(Refused, 'NOTIFICATIONS_TOKEN is not set')
      end

      def send_to(uri, request)
        Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https', **TIMEOUTS) { |http| http.request(request) }
      rescue *NETWORK_ERRORS => e
        raise Unavailable, "#{e.class}: #{e.message}"
      end

      def read(response)
        status = response.code.to_i
        raise Unavailable, "It answered #{status}" if OFF.include?(status)
        raise Refused, "It answered #{status}" unless FOR_CLIENTS.include?(status)

        Answer.new(status: status, body: response.body.present? ? JSON.parse(response.body) : nil)
      end
    end
  end
end
