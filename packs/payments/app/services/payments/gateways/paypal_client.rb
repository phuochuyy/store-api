# frozen_string_literal: true

module Payments
  module Gateways
    # PayPal's REST API. The official Ruby SDK does not cover webhooks, and the app needs few endpoints.
    class PaypalClient
      # PayPal understood the request and did nothing.
      class Refused < StandardError
        attr_reader :issue

        def initialize(message, issue: nil)
          super(message)
          @issue = issue
        end
      end

      # The outcome is unknown, or the app is not set up correctly.
      class Failure < StandardError; end

      HOSTS = { 'sandbox' => 'api-m.sandbox.paypal.com', 'live' => 'api-m.paypal.com' }.freeze
      REFUSALS = [400, 404, 422].freeze
      TIMEOUTS = { open_timeout: 5, read_timeout: 15, write_timeout: 15 }.freeze # customers wait for these calls

      # Access tokens last for hours. They stay in this process: they are as good as the password.
      @tokens = Concurrent::Map.new

      class << self
        attr_reader :tokens

        def environment
          ENV.fetch('PAYPAL_ENVIRONMENT', nil).presence || 'sandbox'
        end
      end

      def initialize(client_id, client_secret)
        @client_id = client_id
        @client_secret = client_secret
        @host = HOSTS.fetch(self.class.environment)
      end

      def get(path)
        call(Net::HTTP::Get.new(path))
      end

      # @param request_id [String] PayPal answers the first response again to a request with the same id
      def post(path, body, request_id:)
        request = Net::HTTP::Post.new(path)
        request['PayPal-Request-Id'] = request_id
        request['Prefer'] = 'return=representation'
        request.body = body.to_json
        call(request)
      end

      private

      def call(request, retried: false)
        request['Content-Type'] = 'application/json'
        request['Authorization'] = "Bearer #{access_token}"
        response = send_request(request)
        if response.code == '401' && !retried # the token was revoked before its time
          self.class.tokens.delete(@client_id)
          return call(request, retried: true)
        end

        parse(response)
      end

      def access_token
        token, expires_at = self.class.tokens[@client_id]
        return token if token && expires_at.future?

        request = Net::HTTP::Post.new('/v1/oauth2/token')
        request.basic_auth(@client_id, @client_secret)
        request.set_form_data(grant_type: 'client_credentials')
        answer = parse(send_request(request))
        self.class.tokens[@client_id] = [answer['access_token'], (answer['expires_in'].to_i - 60).seconds.from_now]
        answer['access_token']
      end

      def send_request(request)
        Net::HTTP.start(@host, 443, use_ssl: true, **TIMEOUTS) { |http| http.request(request) }
      end

      def parse(response)
        body = JSON.parse(response.body.presence || '{}')
        return body if response.is_a?(Net::HTTPSuccess)

        raise error(response, body)
      rescue JSON::ParserError
        raise Failure, "HTTP #{response.code} without JSON"
      end

      def error(response, body)
        detail = Array(body['details']).first || {}
        message = detail['description'] || body['message'] || body['error_description'] || 'No message'
        return Failure.new("HTTP #{response.code}: #{message}") unless REFUSALS.include?(response.code.to_i)

        Refused.new(message, issue: detail['issue'] || body['name'])
      end
    end
  end
end
