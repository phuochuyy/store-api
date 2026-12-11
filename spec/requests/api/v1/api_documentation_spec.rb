require 'rails_helper'

RSpec.describe 'Public API routes', type: :request do
  it 'documents every API and tracking route with the correct HTTP method' do
    get '/api-docs/swagger.json'
    expect(response).to have_http_status(:ok)
    document = response.parsed_body.fetch('paths')
    documented = document.flat_map { |path, operations| operations.keys.map { |verb| [verb, path] } }
    actual = Rails.application.routes.routes.filter_map do |route|
      path = route.path.spec.to_s.delete_suffix('(.:format)').gsub(/:(\w+)/, '{\1}')
      [route.verb.downcase, path] if path.start_with?('/api/v1/', '/track/')
    end
    expect(documented).to match_array(actual)
  end

  it 'routes standalone product collections to their own controllers' do
    %w[reviews wishlists comparisons].each do |collection|
      route = Rails.application.routes.recognize_path("/api/v1/products/#{collection}", method: :get)
      expect(route).to include(controller: "api/v1/products/#{collection}", action: 'index')
    end
  end
end
