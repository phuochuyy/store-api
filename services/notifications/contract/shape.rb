# Compares JSON with an example from this folder. The specs of the store and those of the service both use it, so
# neither side can change what it sends, or what it expects, on its own.
module Shape
  # Every difference in the keys and types, such as "order.currency is missing". An example with null fits anything,
  # and null fits every example: it says which fields may be empty.
  def self.differences(actual, example, path = nil)
    return [] if actual.nil? || example.nil?

    case example
    when Hash then of_hashes(actual, example, path)
    when Array then of_arrays(actual, example, path)
    else type(actual) == type(example) ? [] : ["#{path} is #{actual.inspect}, not like #{example.inspect}"]
    end
  end

  def self.of_hashes(actual, example, path)
    return ["#{path} is not an object"] unless actual.is_a?(Hash)

    (actual.keys | example.keys).flat_map do |key|
      name = [path, key].compact.join('.')
      next "#{name} is missing" unless actual.key?(key)
      next "#{name} is not in the example" unless example.key?(key)

      differences(actual[key], example[key], name)
    end
  end

  def self.of_arrays(actual, example, path)
    return ["#{path} is not a list"] unless actual.is_a?(Array)

    actual.each_with_index.flat_map { |item, index| differences(item, example.first, "#{path}[#{index}]") }
  end

  def self.type(value)
    [true, false].include?(value) ? :boolean : value.class
  end
  private_class_method :of_hashes, :of_arrays, :type
end
