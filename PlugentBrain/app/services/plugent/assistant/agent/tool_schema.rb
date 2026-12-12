# frozen_string_literal: true

class Plugent::Assistant::Agent::ToolSchema
  FORBIDDEN_TENANT_KEYS = %w[accountid tenantid shopid].freeze
  PRIMITIVE_TYPES = %w[string integer number boolean].freeze
  MAX_SCHEMA_DEPTH = 4

  def self.normalize(parameters, depth: 0)
    raise ArgumentError, 'tool_schema_too_deep' if depth > MAX_SCHEMA_DEPTH
    raise ArgumentError, 'invalid_tool_schema' unless parameters.is_a?(Hash)

    schema = parameters.deep_stringify_keys
    raise ArgumentError, 'tool_schema_must_be_object' unless schema['type'] == 'object'

    properties = extract_properties(schema, depth)
    normalized_props = properties.transform_values { |prop_schema| normalize_value(prop_schema, depth: depth + 1) }
    required = normalize_required(schema['required'], normalized_props.keys)
    schema.merge('properties' => normalized_props, 'required' => required, 'additionalProperties' => false)
  end

  def self.extract_properties(schema, depth)
    raise ArgumentError, 'nested_object_properties_required' if depth.positive? && !schema.key?('properties')

    properties = schema.fetch('properties', {})
    raise ArgumentError, 'invalid_tool_properties' unless properties.is_a?(Hash)
    raise ArgumentError, 'tenant_argument_forbidden' if properties.keys.any? { |key| FORBIDDEN_TENANT_KEYS.include?(key.downcase.delete('_-')) }

    properties
  end

  def self.normalize_value(spec, depth:)
    raise ArgumentError, 'tool_schema_too_deep' if depth > MAX_SCHEMA_DEPTH
    raise ArgumentError, 'invalid_tool_schema' unless spec.is_a?(Hash)

    case spec['type']
    when *PRIMITIVE_TYPES then spec
    when 'object' then normalize(spec, depth: depth)
    when 'array' then normalize_array(spec, depth: depth)
    else raise ArgumentError, 'unsupported_schema_type'
    end
  end

  def self.normalize_array(spec, depth:)
    raise ArgumentError, 'array_items_schema_required' unless spec['items'].is_a?(Hash)

    spec.merge('items' => normalize_value(spec['items'], depth: depth + 1))
  end

  def self.normalize_required(raw_required, property_keys)
    keys = Array(raw_required).map(&:to_s)
    raise ArgumentError, 'invalid_required_argument' unless (keys - property_keys).empty?

    keys
  end

  private_class_method :extract_properties, :normalize_value, :normalize_array, :normalize_required
end
