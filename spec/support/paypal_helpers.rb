# frozen_string_literal: true

require_relative 'gateway_helpers'

# PayPal's side of the conversation: `include PaypalHelpers`, then `use_paypal` in a before block.
module PaypalHelpers
  include GatewayHelpers

  API = 'https://api-m.sandbox.paypal.com'
  CERTIFICATE_URL = 'https://api.sandbox.paypal.com/v1/notifications/certs/CERT-360caa42-fca2a594-5a29e601'
  WEBHOOK_ID = '1JE4291016473214C'
  KEY = OpenSSL::PKey::RSA.new(2048)
  CERTIFICATE = OpenSSL::X509::Certificate.new.tap do |certificate|
    certificate.public_key = KEY.public_key
    certificate.not_before = 1.day.ago
    certificate.not_after = 1.year.from_now
    certificate.sign(KEY, OpenSSL::Digest.new('SHA256'))
  end

  SETTINGS = {
    'PAYPAL_CLIENT_ID' => 'client', 'PAYPAL_CLIENT_SECRET' => 'secret', 'PAYPAL_WEBHOOK_ID' => WEBHOOK_ID,
    'PAYPAL_RETURN_URL' => 'https://shop.example.com/paid'
  }.freeze

  TOKEN = { access_token: 'A21', expires_in: 31_668 }.freeze

  def use_paypal
    allow(ENV).to receive(:fetch) do |name, *default, &block|
      SETTINGS[name] || ENV.to_h.fetch(name, *default, &block)
    end
    Payments::Gateways::PaypalClient.tokens.clear
    Rails.cache.delete_matched('paypal_certificate:*')
    stub_request(:post, "#{API}/v1/oauth2/token").to_return(body: TOKEN.to_json)
    stub_request(:get, CERTIFICATE_URL).to_return(body: CERTIFICATE.to_pem)
  end

  def paypal_answers(verb, path, body = {}, status: 200)
    gateway_answers(verb, "#{API}#{path}", body, status: status)
  end

  def paypal_refuses(verb, path, issue)
    paypal_answers(verb, path, { name: 'UNPROCESSABLE_ENTITY', details: [{ issue: issue, description: "#{issue}." }] },
                   status: 422)
  end

  def paypal_order(status = 'PAYER_ACTION_REQUIRED', capture: nil)
    order = { id: '5O190', status: status,
              links: [{ rel: 'self', href: "#{API}/v2/checkout/orders/5O190" },
                      { rel: 'payer-action', href: 'https://www.sandbox.paypal.com/checkoutnow?token=5O190' }] }
    capture ? order.merge(purchase_units: [{ payments: { captures: [paypal_capture(capture)] } }]) : order
  end

  def paypal_capture(status = 'COMPLETED')
    { id: '3C679', status: status, supplementary_data: { related_ids: { order_id: '5O190' } } }
  end

  def paypal_headers(body, key: KEY, webhook_id: WEBHOOK_ID, certificate_url: CERTIFICATE_URL)
    time = Time.current.iso8601
    signature = key.sign('SHA256', ['transmission-1', time, webhook_id, Zlib.crc32(body)].join('|'))
    { 'Paypal-Transmission-Id' => 'transmission-1', 'Paypal-Transmission-Time' => time,
      'Paypal-Transmission-Sig' => Base64.strict_encode64(signature), 'Paypal-Auth-Algo' => 'SHA256withRSA',
      'Paypal-Cert-Url' => certificate_url }
  end

  # Posts a signed event about a PayPal object, as PayPal does.
  def paypal_sends(type, resource, id: "WH-#{SecureRandom.hex(4)}", **signing)
    body = { id: id, event_type: type, resource: resource }.to_json
    post '/api/v1/payments/webhooks/paypal',
         params: body, headers: { 'Content-Type' => 'application/json', **paypal_headers(body, **signing) }
  end
end
