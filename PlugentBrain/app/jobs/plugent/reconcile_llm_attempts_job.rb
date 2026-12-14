# frozen_string_literal: true

class Plugent::ReconcileLlmAttemptsJob < ApplicationJob
  queue_as :low

  def perform(account_ids = nil, stale_after_seconds: Plugent::Assistant::AttemptReconciler::DEFAULT_STALE_AFTER_SECONDS)
    Plugent::Assistant::AttemptReconciler.new.reconcile(account_ids: account_ids, stale_after_seconds: stale_after_seconds)
  end
end
