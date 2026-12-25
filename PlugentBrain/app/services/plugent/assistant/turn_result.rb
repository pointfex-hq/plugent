# frozen_string_literal: true

# Shared decisions for the engine, the accepting worker and presentation.
# Keep the serialized result a hash so queued and replayed turns stay compatible.
module Plugent::Assistant::TurnResult
  PREVIEW_ONLY = %w[agentic_model_text rag_model_text unverified_model_text preview_private_input].freeze

  module_function

  def preview_only?(result)
    PREVIEW_ONLY.include?(result[:reason_code])
  end

  def evidence_required?(result)
    result[:outcome] == 'answer' && (Array(result[:sources]).any? || Array(result[:evidence_dependencies]).any?)
  end

  def rememberable?(result)
    %w[answer clarify].include?(result[:outcome]) && result[:reply_text].present? && !preview_only?(result)
  end
end
