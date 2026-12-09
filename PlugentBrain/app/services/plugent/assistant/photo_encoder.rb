# frozen_string_literal: true

require 'net/http'

module Plugent::Assistant
  class PhotoEncoder
    VERSION = 'clip-vit-b32-e8518f8b-center-v1'
    class Unavailable < StandardError; end

    def self.configured?
      ENV['PLUGENT_PHOTO_ENCODER_URL'].present?
    end

    def call(bytes)
      uri = URI.parse(ENV.fetch('PLUGENT_PHOTO_ENCODER_URL', ''))
      raise Unavailable unless uri.is_a?(URI::HTTP) && uri.host && uri.userinfo.nil?

      request = Net::HTTP::Post.new(uri, 'Content-Type' => 'image/webp')
      request.body = bytes
      http = Net::HTTP.new(uri.host, uri.port, nil)
      http.use_ssl = uri.scheme == 'https'
      http.open_timeout = 2
      http.write_timeout = 3
      http.read_timeout = 8
      http.max_retries = 0
      response = http.request(request)
      raise Unavailable unless response.is_a?(Net::HTTPOK) && response.body.bytesize <= 16.kilobytes

      payload = JSON.parse(response.body)
      vector = payload['embedding']
      raise Unavailable unless payload['version'] == VERSION && valid_vector?(vector)

      vector
    rescue JSON::ParserError, URI::InvalidURIError, IOError, SystemCallError, SocketError, Timeout::Error, OpenSSL::SSL::SSLError
      raise Unavailable
    end

    private

    def valid_vector?(vector)
      vector.is_a?(Array) && vector.length == 512 &&
        vector.all? { |value| value.is_a?(Numeric) && value.finite? && value.abs <= 1 } &&
        (0.99..1.01).cover?(vector.sum { |value| value * value })
    end
  end
end
