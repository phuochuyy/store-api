require 'yaml'
require 'json'

namespace :swagger do
  desc 'Bundle the modular OpenAPI document into swagger.json'
  # Bundling static YAML must also work before the database is configured.
  task :merge do # rubocop:disable Rails/RakeEnvironment
    root = Rails.root.join('swagger/v1')
    spec = YAML.load_file(root.join('swagger.yaml'))
    sources = {}
    resolve = lambda do |ref|
      file, key = ref.fetch('$ref').split('#/', 2)
      source = sources[file] ||= YAML.load_file(root.join(file))
      source.fetch(key)
    end
    spec.fetch('paths').transform_values!(&resolve)
    schemas = spec.fetch('components').fetch('schemas')
    schemas.transform_values!(&resolve)

    normalize = lambda do |node|
      case node
      when Array then node.each(&normalize)
      when Hash
        if (ref = node['$ref'])
          name = ref.split('/').last
          schemas.fetch(name)
          node['$ref'] = "#/components/schemas/#{name}"
        else
          node.each_value(&normalize)
        end
      end
    end
    normalize.call(spec)
    spec.fetch('paths').each do |path, operations|
      operations.each do |verb, operation|
        unless %w[get post put patch delete].include?(verb) && operation.is_a?(Hash) && operation['responses'].present?
          abort "Invalid operation #{verb} at #{path}"
        end
      end
    end
    File.write(root.join('swagger.json'), JSON.pretty_generate(spec))
    puts "Bundled #{spec.fetch('paths').size} paths"
  end
end
