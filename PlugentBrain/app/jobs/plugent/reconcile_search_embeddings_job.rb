# frozen_string_literal: true

# Catches published changes the Owner-triggered jobs missed, such as a publication that finished after its job ran,
# a scheduled entry that became visible or an encoder that was down. Each shop runs in its own job and context.
class Plugent::ReconcileSearchEmbeddingsJob < ApplicationJob
  queue_as :low

  def perform
    return unless Plugent::Assistant::TextEncoder.configured?

    Account.where(status: :active, plugent_catalogue_started: true).select(:id).find_each do |account|
      Plugent::IndexSearchEmbeddingsJob.perform_later(account.id)
    end
  end
end
