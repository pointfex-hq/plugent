# frozen_string_literal: true

class Plugent::Assistant::Agent::ToolRegistry
  NAME_PATTERN = /\A[a-z][a-z0-9_]{1,63}\z/
  DEFAULT_MAX_STRING = 200
  DEFAULT_MAX_ITEMS = 20

  # A timed tool also receives time_budget: the turn's remaining seconds when the call starts.
  Tool = Data.define(:name, :description, :parameters, :read_only, :timed, :handler)
  ValidationResult = Data.define(:ok, :arguments, :error, :message) do
    def ok?
      ok == true
    end
  end

  def initialize
    @tools = {}
  end

  def register(name:, description:, parameters:, read_only: true, timed: false, &handler)
    raise ArgumentError, 'write_tools_not_allowed' unless read_only == true
    raise ArgumentError, 'invalid_tool_name' unless name.is_a?(String) && NAME_PATTERN.match?(name)
    raise ArgumentError, 'missing_tool_handler' unless handler

    normalized_schema = Plugent::Assistant::Agent::ToolSchema.normalize(parameters.deep_dup)
    @tools[name] = Tool.new(
      name: name.dup.freeze, description: description.to_s.dup.freeze,
      parameters: normalized_schema, read_only: true, timed: timed == true, handler: handler
    )
    self
  end

  def any?
    @tools.any?
  end

  def include?(name)
    @tools.key?(name)
  end

  def names
    @tools.keys
  end

  def definitions
    @tools.values.map do |tool|
      Plugent::Assistant::ProviderContract::ToolDefinition.new(
        name: tool.name, description: tool.description, parameters: tool.parameters.deep_dup
      )
    end
  end

  def validate(name, raw_arguments)
    tool = @tools[name]
    return invalid('unknown_tool', "Tool '#{name}' is not allowlisted.") unless tool
    return invalid('invalid_arguments', 'Tool arguments must be a JSON object.') unless raw_arguments.is_a?(Hash)

    validate_object(raw_arguments, tool.parameters, path: nil)
  end

  def execute(name:, arguments:, context:, max_result_bytes:, time_budget: nil)
    raise ArgumentError, 'assistant_context_required' unless context.is_a?(Plugent::AssistantContext)

    tool = @tools.fetch(name)
    options = tool.timed ? { time_budget: time_budget } : {}
    raw = tool.handler.call(arguments: arguments, context: context, **options)
    payload = raw.is_a?(Hash) ? raw : { ok: true, data: raw }
    bounded_result(payload, max_result_bytes)
  rescue StandardError
    { ok: false, error: 'tool_execution_failed', message: 'Tool execution failed safely.' }
  end

  private

  def validate_object(raw_arguments, schema, path:)
    return invalid('invalid_argument_type', "Argument '#{path}' must be an object.") unless raw_arguments.is_a?(Hash)

    args = raw_arguments.transform_keys(&:to_s)
    properties = schema.fetch('properties')
    unknown = args.keys - properties.keys
    return invalid('unexpected_argument', format_key_error('Unexpected argument(s)', unknown, path)) if unknown.any?

    missing = schema.fetch('required') - args.keys
    return invalid('missing_argument', format_key_error('Missing required argument(s)', missing, path)) if missing.any?

    validate_properties(args, properties, schema.fetch('required'), path)
  end

  def validate_properties(args, properties, required_keys, path)
    validated = {}
    args.each do |key, value|
      qualified = qualify_key(path, key)
      return invalid('missing_argument', "Argument '#{qualified}' cannot be null.") if value.nil? && required_keys.include?(key)
      next if value.nil?

      result = validate_value(value, properties.fetch(key), qualified)
      return result unless result.ok?

      validated[key] = result.arguments
    end
    valid_result(validated)
  end

  def validate_value(value, spec, key)
    result = validate_type(value, spec, key)
    return result unless result.ok?

    enum = spec['enum']
    return invalid('invalid_argument_value', "Argument '#{key}' is not in the allowed values.") if enum&.exclude?(result.arguments)

    result
  end

  def validate_type(value, spec, key)
    case spec['type']
    when 'string' then validate_string(value, spec, key)
    when 'integer' then validate_number(value, spec, key, integer_only: true)
    when 'number' then validate_number(value, spec, key, integer_only: false)
    when 'boolean' then validate_boolean(value, key)
    when 'array' then validate_array(value, spec, key)
    when 'object' then validate_object(value, spec, path: key)
    else invalid('invalid_tool_schema', "Unsupported schema type for '#{key}'.")
    end
  end

  def validate_string(value, spec, key)
    return invalid('invalid_argument_type', "Argument '#{key}' must be a valid UTF-8 string.") unless valid_utf8_string?(value)

    max_len = spec.fetch('maxLength', DEFAULT_MAX_STRING)
    min_len = spec.fetch('minLength', 0)
    return invalid('invalid_argument_length', "Argument '#{key}' length is out of bounds.") unless value.length.between?(min_len, max_len)

    valid_result(value)
  end

  def valid_utf8_string?(value)
    value.is_a?(String) && [Encoding::UTF_8, Encoding::US_ASCII].include?(value.encoding) &&
      value.valid_encoding? && value.exclude?("\0")
  end

  def validate_number(value, spec, key, integer_only:)
    return invalid('invalid_argument_type', "Argument '#{key}' has invalid numeric type.") unless valid_numeric_type?(value, integer_only)
    return invalid('invalid_argument_range', "Argument '#{key}' is out of range.") unless in_numeric_range?(value, spec)

    valid_result(value)
  end

  def valid_numeric_type?(value, integer_only)
    return value.is_a?(Integer) if integer_only

    value.is_a?(Integer) || (value.is_a?(Float) && value.finite?)
  end

  def in_numeric_range?(value, spec)
    min_ok = spec['minimum'].nil? || value >= spec['minimum']
    max_ok = spec['maximum'].nil? || value <= spec['maximum']
    min_ok && max_ok
  end

  def validate_boolean(value, key)
    return valid_result(value) if [true, false].include?(value)

    invalid('invalid_argument_type', "Argument '#{key}' must be a boolean.")
  end

  def validate_array(value, spec, key)
    max_items = spec.fetch('maxItems', DEFAULT_MAX_ITEMS)
    return invalid('invalid_argument_type', "Argument '#{key}' must be a bounded array.") unless value.is_a?(Array) && value.size <= max_items

    validated = []
    value.each_with_index do |element, index|
      result = validate_value(element, spec.fetch('items'), "#{key}[#{index}]")
      return result unless result.ok?

      validated << result.arguments
    end
    valid_result(validated)
  end

  def qualify_key(path, key)
    path ? "#{path}.#{key}" : key
  end

  def format_key_error(prefix, keys, path)
    "#{prefix}: #{keys.map { |key| qualify_key(path, key) }.join(', ')}."
  end

  def bounded_result(payload, max_result_bytes)
    # Paged reads may shrink to fit. Resume at the first omitted record.
    data = payload[:data]
    if data.is_a?(Hash) && data[:offset].is_a?(Integer) && data.key?(:ranked_count) && payload[:sources].is_a?(Array)
      rows = data[:items] || data[:entries]
      # Keep the ranked page when optional discovery hints alone would displace candidates.
      if data[:items].is_a?(Array) && %w[price_asc price_desc].include?(data[:sort]) && JSON.generate(payload).bytesize > max_result_bytes
        rows.each { |row| row.delete(:attribute_hints) }
      end
      while rows.is_a?(Array) && rows.size > 1 && JSON.generate(payload).bytesize > max_result_bytes
        rows.pop
        payload[:sources].pop
        payload.delete(:internal_meta)
        data[:next_offset] = data[:offset] + rows.size
        data[:truncated] = true
        data[:coverage_complete] = false if data[:entries]
      end
    end
    # Optional sibling lists must never crowd out the actual shortage or valid lines.
    if data.is_a?(Hash) && JSON.generate(payload).bytesize > max_result_bytes
      [data[:item], *Array(data[:rejected_lines])].compact.each do |entry|
        next unless entry.is_a?(Hash) && entry[:in_stock_options].present?

        entry.delete(:in_stock_options)
        entry[:more_options] = true
      end
    end
    serialized = JSON.generate(payload)
    return payload if serialized.bytesize <= max_result_bytes

    { ok: false, error: 'tool_result_too_large', message: 'Tool result exceeded the maximum allowed size.' }
  end

  def valid_result(value)
    ValidationResult.new(ok: true, arguments: value, error: nil, message: nil)
  end

  def invalid(code, message)
    ValidationResult.new(ok: false, arguments: nil, error: code, message: message)
  end
end
