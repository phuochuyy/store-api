# frozen_string_literal: true

# Stripe's side of the conversation: `include StripeHelpers`, then `use_stripe` in a before block.
module StripeHelpers
  API = 'https://api.stripe.com/v1'
  WEBHOOK_SECRET = 'whsec_test'

  def use_stripe
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('STRIPE_SECRET_KEY', nil).and_return('sk_test_123')
    allow(ENV).to receive(:fetch).with('STRIPE_WEBHOOK_SECRET', nil).and_return(WEBHOOK_SECRET)
    allow(Stripe::APIRequestor).to receive(:sleep_time).and_return(0) # between retries
  end

  # The gateway must never be called while a transaction of the app is open. The spec's own one is not counted.
  def stripe_answers(verb, path, body = {}, status: 200)
    outside = ActiveRecord::Base.connection.open_transactions
    stub_request(verb, "#{API}#{path}").to_return do
      expect(ActiveRecord::Base.connection.open_transactions).to eq(outside), "#{verb} #{path} inside a transaction"
      { status: status, body: body.to_json }
    end
  end

  def stripe_refuses(verb, path, message = 'Refused')
    stripe_answers(verb, path, { error: { type: 'invalid_request_error', message: message } }, status: 400)
  end

  def intent(status = 'requires_payment_method', id: 'pi_1')
    { id: id, object: 'payment_intent', status: status, client_secret: "#{id}_secret_x" }
  end

  def stripe_refund(status = 'succeeded', id: 're_1', **attributes)
    { id: id, object: 'refund', status: status, payment_intent: 'pi_1', metadata: {} }.merge(attributes)
  end

  def stripe_signature(body, secret: WEBHOOK_SECRET, at: Time.current)
    signature = Stripe::Webhook::Signature.compute_signature(at.to_time, body, secret)
    Stripe::Webhook::Signature.generate_header(at.to_time, signature)
  end

  # Posts a signed event about a Stripe object (or its id), as Stripe does.
  def stripe_sends(type, object, id: "evt_#{SecureRandom.hex(4)}", **signing)
    object = { id: object } if object.is_a?(String)
    body = { id: id, object: 'event', type: type, data: { object: object } }.to_json
    post '/api/v1/payments/webhooks/stripe',
         params: body, headers: { 'Content-Type' => 'application/json',
                                  'Stripe-Signature' => stripe_signature(body, **signing) }
  end
end
