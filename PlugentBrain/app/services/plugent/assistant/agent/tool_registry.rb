# frozen_string_literal: true

class Plugent::Assistant::Agent::ToolRegistry
  NAME_PATTERN = /\A[a-z][a-z0-9_]{1,63}\z/
  FORBIDDEN_TENANT_KEYS = %w[account_id tenant_id shop_id].freeze
  DEFAULT_MAX_STRING = 200
  DEFAULT_MAX_ITEMS = 20

  Tool = Data.define(:name, :description, :parameters, :read_only, :handler)
  ValidationResult = Data.define(:ok, :arguments, :error, :message) do
    def ok?
      ok == true
    end
  end

  def initialize
    @tools = {}
  end

  def register(name:, description:, parameters:, read_only: true, &handler)
    raise ArgumentError, 'write_tools_not_allowed' unless read_only == true
    raise ArgumentError, 'invalid_tool_name' unless name.is_a?(String) && NAME_PATTERN.match?(name)
    raise ArgumentError, 'missing_tool_handler' unless handler

    normalized_schema = normalize_schema(parameters)
    @tools[name] = Tool.new(
      name: name.dup.freeze, description: description.to_s.dup.freeze,
      parameters: normalized_schema, read_only: true, handler: handler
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
        name: tool.name, description: tool.description, parameters: tool.parameters
      )
    end
  end

  def validate(name, raw_arguments)
    tool = @tools[name]
    return invalid('unknown_tool', "Tool '#{name}' is not allowlisted.") unless tool
    return invalid('invalid_arguments', 'Tool arguments must be a JSON object.') unless raw_arguments.is_a?(Hash)

    validate_object(raw_arguments, tool.parameters)
  end

  def execute(name:, arguments:, context:, max_result_bytes:)
    raise ArgumentError, 'assistant_context_required' unless context.is_a?(Plugent::AssistantContext)

    tool = @tools.fetch(name)
    raw = tool.handler.call(arguments: arguments, context: context)
    payload = raw.is_a?(Hash) ? raw : { ok: true, data: raw }
    bounded_result(payload, max_result_bytes)
  rescue StandardError
    { ok: false, error: 'tool_execution_failed', message: 'Tool execution failed safely.' }
  end

  private

  def normalize_schema(parameters)
    raise ArgumentError, 'invalid_tool_schema' unless parameters.is_a?(Hash)

    schema = parameters.deep_stringify_keys
    raise ArgumentError, 'tool_schema_must_be_object' unless schema['type'] == 'object'

    properties = schema.fetch('properties', {})
    raise ArgumentError, 'invalid_tool_properties' unless properties.is_a?(Hash)
    raise ArgumentError, 'tenant_argument_forbidden' if properties.keys.intersect?(FORBIDDEN_TENANT_KEYS)

    schema.merge('properties' => properties, 'required' => Array(schema['required']).map(&:to_s), 'additionalProperties' => false)
  end

  def validate_object(raw_arguments, schema)
    args = raw_arguments.transform_keys(&:to_s)
    properties = schema.fetch('properties')
    unknown = args.keys - properties.keys
    return invalid('unexpected_argument', "Unexpected argument(s): #{unknown.join(', ')}.") if unknown.any?

    missing = schema.fetch('required') - args.keys
    return invalid('missing_argument', "Missing required argument(s): #{missing.join(', ')}.") if missing.any?

    validate_properties(args, properties, schema.fetch('required'))
  end

  def validate_properties(args, properties, required_keys)
    validated = {}
    args.each do |key, value|
      return invalid('missing_argument', "Argument '#{key}' cannot be null.") if value.nil? && required_keys.include?(key)
      next if value.nil?

      error = validate_value(value, properties.fetch(key), key)
      return error if error

      validated[key] = value
    end
    ValidationResult.new(ok: true, arguments: validated, error: nil, message: nil)
  end

  def validate_value(value, spec, key)
    type_error = validate_type(value, spec, key)
    return type_error if type_error

    enum = spec['enum']
    return invalid('invalid_argument_value', "Argument '#{key}' is not in the allowed values.") if enum&.exclude?(value)

    nil
  end

  def validate_type(value, spec, key)
    case spec['type']
    when 'string' then validate_string(value, spec, key)
    when 'integer' then validate_number(value, spec, key, integer_only: true)
    when 'number' then validate_number(value, spec, key, integer_only: false)
    when 'boolean' then validate_boolean(value, key)
    when 'array' then validate_array(value, spec, key)
    when 'object' then validate_nested_object(value, key)
    else invalid('invalid_tool_schema', "Unsupported schema type for '#{key}'.")
    end
  end

  def validate_string(value, spec, key)
    return invalid('invalid_argument_type', "Argument '#{key}' must be a valid UTF-8 string.") unless valid_utf8_string?(value)

    max_len = spec.fetch('maxLength', DEFAULT_MAX_STRING)
    min_len = spec.fetch('minLength', 0)
    return invalid('invalid_argument_length', "Argument '#{key}' length is out of bounds.") unless value.length.between?(min_len, max_len)

    nil
  end

  def valid_utf8_string?(value)
    value.is_a?(String) && [Encoding::UTF_8, Encoding::US_ASCII].include?(value.encoding) &&
      value.valid_encoding? && value.exclude?("\0")
  end

  def validate_number(value, spec, key, integer_only:)
    return invalid('invalid_argument_type', "Argument '#{key}' has invalid numeric type.") unless valid_numeric_type?(value, integer_only)
    return invalid('invalid_argument_range', "Argument '#{key}' is out of range.") unless in_numeric_range?(value, spec)

    nil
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
    return if [true, false].include?(value)

    invalid('invalid_argument_type', "Argument '#{key}' must be a boolean.")
  end

  def validate_array(value, spec, key)
    max_items = spec.fetch('maxItems', DEFAULT_MAX_ITEMS)
    return invalid('invalid_argument_type', "Argument '#{key}' must be a bounded array.") unless value.is_a?(Array) && value.size <= max_items
    return unless spec['items'].is_a?(Hash)

    value.each do |element|
      error = validate_value(element, spec['items'], key)
      return error if error
    end
    nil
  end

  def validate_nested_object(value, key)
    return if value.is_a?(Hash)

    invalid('invalid_argument_type', "Argument '#{key}' must be an object.")
  end

  def bounded_result(payload, max_result_bytes)
    serialized = JSON.generate(payload)
    return payload if serialized.bytesize <= max_result_bytes

    { ok: false, error: 'tool_result_too_large', message: 'Tool result exceeded the maximum allowed size.' }
  end

  def invalid(code, message)
    ValidationResult.new(ok: false, arguments: nil, error: code, message: message)
  end
end
