require 'rails_helper'

RSpec.describe 'Health checks', type: :request do
  # /health/all (OkComputer) is the readiness check docker-compose.prod.yml uses, so it has to pass
  # when the database and Redis are up.
  it 'passes every check when the database and Redis are reachable' do
    get '/health/all'

    expect(response).to have_http_status(:ok), -> { response.body }
    expect(response.body).to include('database: PASSED', 'redis: PASSED', 'sidekiq: PASSED')
  end

  # The liveness answer, also served at the root, needs no token.
  %w[/api/v1/health /].each do |path|
    it "answers #{path} without a token" do
      get path

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('status' => 'ok', 'version' => 'v1', 'database' => 'connected')
    end
  end
end
