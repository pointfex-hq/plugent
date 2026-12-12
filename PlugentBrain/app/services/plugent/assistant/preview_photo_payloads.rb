# frozen_string_literal: true

module Plugent::Assistant
  class PreviewPhotoPayloads
    def initialize(url: ENV['PLUGENT_PREVIEW_PHOTO_REDIS_URL'])
      @url = url
    end

    def set(key, text, photo, lifetime)
      raise Plugent::RequestError.new(:service_unavailable, 'photo_storage_unavailable') if @url.blank?

      # A separate Redis database on the queue server still shares its backups.
      if same_queue_server? || redis.config(:get, 'save', 'appendonly') != { 'save' => '', 'appendonly' => 'no' }
        raise Plugent::RequestError.new(:service_unavailable, 'photo_storage_unavailable')
      end

      redis.set(key, JSON.generate(text: text, bytes: Base64.strict_encode64(photo)), nx: true, ex: lifetime.to_i)
    rescue Redis::BaseError, URI::InvalidURIError, ArgumentError
      raise Plugent::RequestError.new(:service_unavailable, 'photo_storage_unavailable')
    end

    def take(key)
      return if @url.blank? || same_queue_server?

      raw = redis.getdel(key)
      return unless raw

      payload = JSON.parse(raw, symbolize_names: true)
      { text: payload.fetch(:text), bytes: Base64.strict_decode64(payload.fetch(:bytes)) }
    rescue Redis::BaseError, JSON::ParserError, URI::InvalidURIError, ArgumentError
      nil
    end

    def delete(key)
      redis.del(key) if @url.present? && !same_queue_server?
    rescue Redis::BaseError, URI::InvalidURIError, ArgumentError
      # The volatile key still expires even when a delete request cannot reach Redis.
      nil
    end

    private

    def same_queue_server?
      photo = URI.parse(@url)
      queue = URI.parse(ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'))
      photo.host == queue.host && (photo.port || 6379) == (queue.port || 6379)
    end

    def redis
      @redis ||= Redis.new(url: @url, timeout: 2)
    end
  end
end
