# frozen_string_literal: true

module Plugent::Assistant::OfflineToolReplay
  # Exercise the real wire serializer with fictional input. Never opens a connection.
  def replay_tool_contract?
    return false unless configured? && supports_tools?

    contract = Plugent::Assistant::ProviderContract
    tools = Plugent::Assistant::Tools::BusinessTools.default_registry(agentic: true).definitions
    messages = [contract.user_message('Nila price?')]
    request = contract.request(messages: messages, tools: tools)
    wire = JSON.parse(build_completion_request(request).body)
    return false unless wire.fetch('tools').any?

    replay_tool_result(request, tools.first)
  end

  private

  def replay_tool_result(request, tool)
    contract = Plugent::Assistant::ProviderContract
    call = contract::ToolCall.new(id: 'fixture_1', name: tool.name, arguments: {}, raw_arguments: '{}', malformed: false)
    messages = request.messages + [
      contract.assistant_message(tool_calls: [call]),
      contract.tool_message(tool_call_id: call.id, name: call.name, content: '{"fixture":"test_result"}')
    ]
    body = JSON.parse(build_completion_request(request.with(messages: messages)).body)
    JSON.generate(body.fetch('contents') { body.fetch('messages') }).include?('test_result')
  end
end
