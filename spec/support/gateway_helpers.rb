# frozen_string_literal: true

module GatewayHelpers
  # Stubs a gateway's API. The app must never call it while a transaction is open: a rollback cannot take
  # money back. The spec's own transaction is not counted.
  def gateway_answers(verb, url, body, status: 200)
    outside = ActiveRecord::Base.connection.open_transactions
    stub_request(verb, url).to_return do
      expect(ActiveRecord::Base.connection.open_transactions).to eq(outside), "#{verb} #{url} inside a transaction"
      { status: status, body: body.to_json }
    end
  end
end
