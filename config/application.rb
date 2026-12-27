require_relative 'boot'

require 'rails/all'

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

require_relative '../lib/logs'
require_relative '../lib/traces'

module StoreApi
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.0

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks logs logs.rb traces traces.rb])

    # Each package in packs/ has an app/ like the one at the root, with the same rules for names.
    config.paths.add 'packs', eager_load: true, glob: '*/app/{*,*/concerns}',
                              exclude: Dir.glob('*/app/views', base: "#{config.root}/packs")
    config.paths['app/views'].concat(Dir.glob("#{config.root}/packs/*/app/views"))

    # Only loads a smaller set of middleware suitable for API only apps.
    # Middleware like session, flash, cookies can be added back manually.
    # Skip views, helpers and assets when generating a new resource.
    config.api_only = true

    # Add Rack::Attack middleware for rate limiting
    config.middleware.use Rack::Attack

    # Product images are stored as uploaded; no variants are generated. Without this,
    # Rails 8.1 warns at boot that image_processing is missing. Add the
    # image_processing gem and remove this line before calling `image.variant`.
    config.active_storage.variant_processor = :disabled

    # Not a secret. The keys come from secret_key_base: see the models that call `encrypts`.
    config.active_record.encryption.key_derivation_salt = 'store-api'

    # Set default URL options for general URL generation
    config.default_url_options = { host: 'localhost', port: 3000, protocol: 'http' }

    # Database connection retry configuration
    config.after_initialize do

      ActiveRecord::Base.connection_pool.with_connection do |connection|
        connection.execute('SELECT 1') if connection.active?
      end
      Rails.logger.info 'Database connection established successfully'
    rescue ActiveRecord::ConnectionNotEstablished, PG::ConnectionBad => e
      Rails.logger.warn "Database connection failed: #{e.message}. Retrying..."
      sleep(2)
      retry

    end
  end
end
