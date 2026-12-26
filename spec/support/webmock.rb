require 'webmock/rspec'

# Specs never reach the internet: a request without a stub fails. Elasticsearch is the exception.
search_host = URI(ENV['ELASTICSEARCH_URL'].presence || 'http://localhost').host
WebMock.disable_net_connect!(allow_localhost: true, allow: search_host)
