# frozen_string_literal: true

module Plugent
  class IndexCataloguePhotoJob < ApplicationJob
    queue_as :default
    retry_on Assistant::PhotoEncoder::Unavailable, wait: 15.seconds, attempts: 3

    def perform(account_id, actor_id, image_id)
      return unless Assistant::PhotoEncoder.configured?

      actor = User.find_by(id: actor_id)
      return unless actor

      original = in_shop(account_id, actor) do
        CatalogueImage.where(account_id: account_id, id: image_id)
                      .where.not(photo_embedding_version: Assistant::PhotoEncoder::VERSION)
                      .or(CatalogueImage.where(account_id: account_id, id: image_id, photo_embedding_version: nil))
                      .pick(:bytes)
      end
      return unless original

      vector = Assistant::PhotoEncoder.new.call(original)
      in_shop(account_id, actor) do
        image = CatalogueImage.lock.find_by(account_id: account_id, id: image_id)
        next unless image&.bytes == original

        image.update!(photo_embedding: vector, photo_embedding_version: Assistant::PhotoEncoder::VERSION,
                      photo_embedding_digest: Digest::SHA256.hexdigest(original))
      end
    rescue ShopContext::MissingMembership, ShopContext::WriteDenied, ShopContext::DeletionPending
      nil
    end

    private

    def in_shop(account_id, actor, &)
      ShopContext.with(account_id: account_id, actor: actor, write: true, &)
    end
  end
end
