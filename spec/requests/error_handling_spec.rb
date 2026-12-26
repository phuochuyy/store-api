require 'rails_helper'

# Guards the rescue_from ordering in ErrorHandling: specific handlers must win over the
# StandardError catch-all, which rescue_from consults first when it is declared last.
RSpec.describe 'API error handling', type: :request do
  let(:user) { create(:user) }

  it 'maps ActiveRecord::RecordNotFound to 404 without leaking SQL' do
    get '/api/v1/carts/0/items', headers: auth_headers(user)

    expect(response).to have_http_status(:not_found)
    expect(response.parsed_body).to include('success' => false, 'message' => 'Cart not found')
    expect(response.body).not_to include('WHERE')
  end

  it 'maps ActionController::ParameterMissing to 400' do
    cart = create(:cart, user: user)
    item = create(:cart_item, cart: cart)

    patch "/api/v1/carts/#{cart.id}/items/#{item.id}", params: {}.to_json, headers: auth_headers(user)

    expect(response).to have_http_status(:bad_request)
    expect(response.parsed_body).to include('success' => false, 'message' => 'Missing parameter')
  end

  # These are mistakes of the client: a 500 would count as an error of the store.
  describe 'a request that cannot be read' do
    let(:json) { { 'Content-Type' => 'application/json' } }

    before { expect(ErrorReport).not_to receive(:call) }

    it 'answers 400 to invalid JSON, with and without a token' do
      [json, auth_headers(user)].each do |headers|
        post '/api/v1/auth/login', params: '{"email":}', headers: headers

        expect(response).to have_http_status(:bad_request)
        expect(response.parsed_body).to eq('success' => false, 'message' => 'The request body is not valid JSON')
      end
    end

    it 'answers 400 to null characters, at any depth' do
      ['{"email":"a\u0000@example.com","password":"x"}', '{"email":[{"a":"\u0000"}],"password":"x"}',
       '{"email":"a@example.com","password":"x","a\u0000":1}'].each do |body|
        post '/api/v1/auth/login', params: body, headers: json

        expect(response).to have_http_status(:bad_request)
        expect(response.parsed_body['message']).to eq('Null characters are not allowed')
      end
      %w[/api/v1/products/search?q=a%00 /api/v1/products/suggestions?search=%00 /api/v1/products/%00].each do |path|
        get path
        expect(response).to have_http_status(:bad_request), path
      end
    end
  end
end
