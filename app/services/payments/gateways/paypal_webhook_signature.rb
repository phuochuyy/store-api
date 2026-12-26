# frozen_string_literal: true

module Payments
  module Gateways
    # Checks that PayPal sent a webhook, as PayPal describes it for doing so without calling its API: the
    # signature covers the transmission's id and time, our webhook's id and a checksum of the raw body.
    # https://developer.paypal.com/api/rest/webhooks/rest/
    class PaypalWebhookSignature
      class CertificateUnavailable < StandardError; end

      # The request names the certificate, so only PayPal's own address for them is trusted.
      CERTIFICATE_HOSTS = {
        'sandbox' => %w[api.sandbox.paypal.com api-m.sandbox.paypal.com],
        'live' => %w[api.paypal.com api-m.paypal.com]
      }.freeze
      CERTIFICATE_PATH = %r{\A/v1/notifications/certs/[\w-]+\z}

      def initialize(raw_body, headers, webhook_id)
        @raw_body = raw_body
        @webhook_id = webhook_id
        @id, @time, @signature, @certificate_url, @algorithm =
          %w[Id Time Sig].map { |name| headers["Paypal-Transmission-#{name}"].to_s } +
          %w[Cert-Url Auth-Algo].map { |name| headers["Paypal-#{name}"].to_s }
      end

      # @raise [CertificateUnavailable] When PayPal does not answer
      def valid?
        return false if [@id, @time, @signature].any?(&:blank?) || @algorithm != 'SHA256withRSA'

        certificate = trusted_certificate
        return false unless certificate && Time.current.between?(certificate.not_before, certificate.not_after)

        message = [@id, @time, @webhook_id, Zlib.crc32(@raw_body)].join('|')
        certificate.public_key.verify('SHA256', Base64.decode64(@signature), message)
      rescue OpenSSL::OpenSSLError
        false
      end

      private

      def trusted_certificate
        uri = URI.parse(@certificate_url)
        return unless trusted?(uri)

        pem = Rails.cache.fetch("paypal_certificate:#{uri.host}#{uri.path}", expires_in: 1.day, skip_nil: true) do
          download(uri)
        end
        OpenSSL::X509::Certificate.new(pem) if pem
      rescue URI::InvalidURIError
        nil
      end

      def trusted?(uri)
        uri.scheme == 'https' && uri.port == 443 && uri.path.match?(CERTIFICATE_PATH) &&
          CERTIFICATE_HOSTS.fetch(PaypalClient.environment).include?(uri.host)
      end

      def download(uri)
        response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, **PaypalClient::TIMEOUTS) do |http|
          http.get(uri.path)
        end
        return response.body if response.is_a?(Net::HTTPSuccess)
        return if response.is_a?(Net::HTTPClientError)

        raise CertificateUnavailable, "HTTP #{response.code}"
      rescue SystemCallError, SocketError, Timeout::Error, OpenSSL::SSL::SSLError, IOError => e
        raise CertificateUnavailable, "#{e.class}: #{e.message}"
      end
    end
  end
end
