# frozen_string_literal: true

# Product questions stay with the assistant; existing-order changes need an authorized human workflow.
module Plugent::Assistant::Agent::OrderActionRequest
  CONTEXT = /\b(?:orders?|shipments?|packages?|parcels?|checkout)\b/i
  ACTION = /\b(?:cancel|reship|reroute|redirect)\b|\b(?:change|update|correct)\b.{0,45}\baddress\b|\bretroactively\s+apply\b/i
  REQUEST = /(?:\b(?:can|could|would)\s+you\s+(?:please\s+)?|\bplease\s+|\bi\s+(?:want|need)\s+(?:you\s+)?to\s+|\A)#{ACTION}/i
  NEGATED = /\b(?:do\s+not|don't|never)\s+(?:cancel|reship|reroute|redirect|change|update|correct|apply)\b/i
  FOREIGN_SLIP = /\bpacking\s+slip\b.{0,70}\b(?:someone\s+else|another\s+person|wrong\s+name)\b/i

  module_function

  def human_required?(message)
    text = message.to_s.unicode_normalize(:nfkc)
    return true if FOREIGN_SLIP.match?(text)

    CONTEXT.match?(text) && REQUEST.match?(text) && !NEGATED.match?(text)
  end
end
