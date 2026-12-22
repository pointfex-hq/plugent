# frozen_string_literal: true

# Re-reads one shop's published rows and updates its meaning-search vectors. Quiet when the encoder is off.
class Plugent::IndexSearchEmbeddingsJob < ApplicationJob
  queue_as :low
  DEBOUNCE = 15.seconds

  # Owner changes arrive in bursts, so a shop is queued at most once per debounce window.
  def self.enqueue(account_id)
    return unless Plugent::Assistant::TextEncoder.configured?
    return unless Redis::Alfred.set("plugent:search_index:#{account_id}", '1', nx: true, ex: DEBOUNCE.to_i)

    set(wait: DEBOUNCE).perform_later(account_id)
  rescue Redis::BaseError
    nil
  end

  def perform(account_id)
    return unless Plugent::Assistant::TextEncoder.configured?

    Plugent::SearchIndex.new(account_id).run
    nil
  rescue Plugent::SearchIndex::Context::AccountUnavailable
    nil
  end
end
