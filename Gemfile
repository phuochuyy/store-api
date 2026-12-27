source 'https://rubygems.org'

# Core Rails
gem 'bootsnap', require: false
gem 'ostruct'
gem 'pg', '~> 1.7'
gem 'puma', '>= 5.0'
gem 'rails', '~> 8.1.4'
gem 'tzinfo-data', platforms: %i[windows jruby]

# Authentication
gem 'bcrypt', '~> 3.1.7'
gem 'jwt'
gem 'rotp', '~> 6.3' # The codes of authenticator apps

# DynamoDB (for revoked tokens) and S3 (for uploaded files)
gem 'aws-sdk-dynamodb', '~> 1.191', require: false
gem 'aws-sdk-s3', '~> 1.250', require: false

# Redis (for caching and background jobs)
gem 'hiredis-client'
gem 'redis', '~> 6.1'

# Rate Limiting
gem 'rack-attack'

# Environment Variables
gem 'figaro'

# Background Jobs
gem 'sidekiq'
gem 'sidekiq-cron'

# Logging & Monitoring
gem 'lograge'
gem 'sentry-rails'
gem 'sentry-ruby'

# Health Checks
gem 'okcomputer'

# Metrics
gem 'prometheus-client', '~> 5.0', require: ['prometheus/client', 'prometheus/client/formats/text']

# Traces. lib/traces.rb loads them, only when there is somewhere to send the traces
gem 'opentelemetry-exporter-otlp', require: false
gem 'opentelemetry-instrumentation-action_pack', require: false
gem 'opentelemetry-instrumentation-net_http', require: false
gem 'opentelemetry-instrumentation-pg', require: false
gem 'opentelemetry-instrumentation-rack', require: false
gem 'opentelemetry-instrumentation-redis', require: false
gem 'opentelemetry-instrumentation-sidekiq', require: false
gem 'opentelemetry-sdk', require: false

# Request Tracking
gem 'request_store'

# API
gem 'active_model_serializers'
gem 'rack-cors'
gem 'rswag-api'
gem 'rswag-ui'

# Pagination
gem 'kaminari'

# Search (Elasticsearch, SEARCH_BACKEND=elasticsearch)
gem 'elasticsearch', '~> 9.6'
gem 'searchkick', '~> 6.2'

# Payments
gem 'stripe', '~> 22.0'

# Invoices as PDF
gem 'matrix' # Prawn 2.4 needs it and does not ask for it
gem 'prawn', '~> 2.4'
gem 'prawn-table', '~> 0.2.2'
# ttfunk 1.8.0 describes embedded fonts wrongly, and Adobe Acrobat can then drop
# accented letters (prawnpdf/ttfunk#123). Prawn 2.5.0 needs a ttfunk newer than
# 1.7, so this keeps it out as well until ttfunk has a release with the fix.
gem 'ttfunk', '~> 1.7', '!= 1.8.0'

group :development, :test do
  # Testing
  gem 'bullet'
  gem 'database_cleaner-active_record'
  gem 'factory_bot_rails'
  gem 'rspec-rails'
  gem 'shoulda-matchers'
  gem 'simplecov', require: false
  gem 'webmock', require: false

  # Debugging
  gem 'debug', platforms: %i[mri windows], require: 'debug/prelude'
  # API Documentation
  gem 'rswag-specs'
  # Code Quality & Security
  gem 'brakeman', require: false
  gem 'bundler-audit', require: false
  gem 'packwerk', require: false
  gem 'rubocop', require: false
  gem 'rubocop-rails', require: false
  # Development Tools
  gem 'better_errors'               # Better error pages
  gem 'binding_of_caller'           # Better debugging
  gem 'letter_opener'               # View emails in browser
  gem 'ruby-lsp'                    # Ruby Language Server Protocol
end
