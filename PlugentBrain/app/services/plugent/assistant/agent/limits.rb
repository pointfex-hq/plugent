# frozen_string_literal: true

class Plugent::Assistant::Agent::Limits
  DEFAULTS = {
    max_model_rounds: [4, 1..8, 'PLUGENT_AGENT_MAX_ROUNDS', :int],
    max_tool_calls: [6, 1..12, 'PLUGENT_AGENT_MAX_TOOL_CALLS', :int],
    max_input_chars: [2_000, 100..4_000, 'PLUGENT_AGENT_MAX_INPUT_CHARS', :int],
    max_history_messages: [12, 0..30, 'PLUGENT_AGENT_MAX_HISTORY_MESSAGES', :int],
    max_output_chars: [1_500, 100..4_000, 'PLUGENT_AGENT_MAX_OUTPUT_CHARS', :int],
    max_tool_result_bytes: [4_096, 256..16_384, 'PLUGENT_AGENT_MAX_TOOL_RESULT_BYTES', :int],
    per_call_timeout_seconds: [20.0, 1.0..60.0, 'PLUGENT_AGENT_CALL_TIMEOUT_SECONDS', :float],
    total_turn_timeout_seconds: [60.0, 2.0..120.0, 'PLUGENT_AGENT_TURN_TIMEOUT_SECONDS', :float],
    max_identical_tool_calls: [1, 1..3, 'PLUGENT_AGENT_MAX_IDENTICAL_TOOL_CALLS', :int]
  }.freeze

  attr_reader(*DEFAULTS.keys)

  def self.from_env(overrides = {})
    agentic = Plugent::Assistant::PreviewMode.engine == 'agentic'
    values = DEFAULTS.each_with_object({}) do |(key, (default, range, env_key, kind)), acc|
      default = 10 if agentic && key == :max_tool_calls
      default = range.end if agentic && key == :max_output_chars
      raw = overrides.key?(key) ? overrides[key] : ENV[env_key].presence
      acc[key] = parse_value(raw, default, range, kind)
    end
    new(values)
  end

  def self.parse_value(raw, default, range, kind)
    return default if raw.nil?

    parsed = convert_value(raw, kind)
    parsed.clamp(range.begin, range.end)
  rescue ArgumentError, TypeError
    default
  end

  def self.convert_value(raw, kind)
    return Float(raw) if kind == :float
    return raw if raw.is_a?(Integer)

    Integer(raw, 10)
  end

  def initialize(values)
    DEFAULTS.each_key { |key| instance_variable_set(:"@#{key}", values.fetch(key)) }
    freeze
  end

  private_class_method :parse_value, :convert_value
end
