# frozen_string_literal: true

require 'net/http'

class Plugent::Assistant::PhotoEncoder
  VERSION = 'clip-vit-b32-e8518f8b-center-white-v3'
  MAX_QUERY_VIEWS = 10
  class Unavailable < StandardError; end

  def self.configured?
    !Plugent::Assistant::PreviewPolicy.photo_matching_disabled? && ENV['PLUGENT_PHOTO_ENCODER_URL'].present?
  end

  def call(bytes)
    vector = fetch_embeddings(bytes)['embedding']
    raise Unavailable unless valid_vector?(vector)

    vector
  end

  def query(bytes, balanced: false)
    suffix = balanced ? '/query/balanced' : '/query'
    vectors = fetch_embeddings(bytes, suffix: suffix)['embeddings']
    raise Unavailable unless vectors.is_a?(Array) && vectors.size.between?(0, MAX_QUERY_VIEWS) && vectors.all? { |vector| valid_vector?(vector) }

    vectors
  end

  private

  def fetch_embeddings(bytes, suffix: nil)
    response = post_image(endpoint(suffix), bytes)
    limit = (suffix ? MAX_QUERY_VIEWS : 1) * 16.kilobytes
    raise Unavailable unless response.is_a?(Net::HTTPOK) && response.body.bytesize <= limit

    payload = JSON.parse(response.body)
    raise Unavailable unless payload.is_a?(Hash) && payload['version'] == VERSION

    payload
  rescue JSON::ParserError, URI::InvalidURIError, IOError, SystemCallError, SocketError, Timeout::Error, OpenSSL::SSL::SSLError
    raise Unavailable
  end

  def endpoint(suffix)
    uri = URI.parse(ENV.fetch('PLUGENT_PHOTO_ENCODER_URL', ''))
    raise Unavailable unless uri.is_a?(URI::HTTP) && uri.host && uri.userinfo.nil?

    uri.path = "#{uri.path.delete_suffix('/')}#{suffix}" if suffix
    uri
  end

  def post_image(uri, bytes)
    request = Net::HTTP::Post.new(uri, 'Content-Type' => 'image/webp')
    request.body = bytes
    http = Net::HTTP.new(uri.host, uri.port, nil)
    http.use_ssl = uri.scheme == 'https'
    http.open_timeout = 2
    http.write_timeout = 3
    http.read_timeout = 8
    http.max_retries = 0
    http.request(request)
  end

  def valid_component?(value)
    value.is_a?(Numeric) && value.finite? && value.abs <= 1
  end

  def valid_vector?(vector)
    vector.is_a?(Array) && vector.length == 512 &&
      vector.all? { |value| valid_component?(value) } &&
      (0.99..1.01).cover?(vector.sum { |value| value * value })
  end
end
