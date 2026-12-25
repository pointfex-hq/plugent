# frozen_string_literal: true

# Both the web input boundary and the worker read the server profile.
module Plugent::Assistant::PreviewMode
  module_function

  def engine
    mode = ENV['PLUGENT_REPLY_MODE']
    %w[agentic rag].include?(mode) ? mode : 'agent'
  end

  def label
    case engine
    when 'agentic' then 'Agentic'
    when 'rag' then "RAG #{Plugent::Assistant::Agent::RagTurn.top_k}"
    else Plugent::Assistant::Agent::TerminalPlan.relaxed? ? 'Relaxed' : 'Verified'
    end
  end
end
