# frozen_string_literal: true

module Plugent::Assistant::ProviderContract
  ROLES = %w[system user assistant tool].freeze

  Message = Data.define(:role, :content, :tool_calls, :tool_call_id, :name)
  ToolDefinition = Data.define(:name, :description, :parameters)

  ToolCall = Data.define(:id, :name, :arguments, :raw_arguments, :malformed) do
    def malformed?
      malformed == true
    end
  end

  Request = Data.define(:messages, :tools, :max_output_tokens, :timeout_seconds, :temperature, :deadline)

  Response = Data.define(:content, :tool_calls, :finish_reason, :usage, :provider, :model, :model_version, :telemetry) do
    def tool_calls?
      tool_calls.any?
    end

    def final_text?
      content.present? && tool_calls.empty?
    end
  end

  module_function

  def system_message(content)
    Message.new(role: 'system', content: content.to_s, tool_calls: [].freeze, tool_call_id: nil, name: nil)
  end

  def user_message(content)
    Message.new(role: 'user', content: content.to_s, tool_calls: [].freeze, tool_call_id: nil, name: nil)
  end

  def assistant_message(content: nil, tool_calls: [])
    Message.new(role: 'assistant', content: content, tool_calls: Array(tool_calls).dup.freeze, tool_call_id: nil, name: nil)
  end

  def tool_message(tool_call_id:, name:, content:)
    Message.new(role: 'tool', content: content.to_s, tool_calls: [].freeze, tool_call_id: tool_call_id.to_s, name: name.to_s)
  end

  # Cached prompt tokens are a subset of input tokens. A missing or inconsistent count stays unknown
  # (nil) rather than zero, so it can never lower a charge or overstate cache use.
  def cached_tokens(value, input_tokens)
    value if value.is_a?(Integer) && value >= 0 && (input_tokens.nil? || value <= input_tokens)
  end

  def request(messages:, tools: [], **options)
    Request.new(
      messages: Array(messages).dup.freeze,
      tools: Array(tools).dup.freeze,
      max_output_tokens: options[:max_output_tokens],
      timeout_seconds: options[:timeout_seconds],
      temperature: options.fetch(:temperature, 0),
      deadline: options[:deadline]
    )
  end
end
