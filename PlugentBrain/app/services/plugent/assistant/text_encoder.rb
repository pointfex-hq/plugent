# frozen_string_literal: true

require 'net/http'

# Client for the local text encoder in docker/plugent-text. It is off unless PLUGENT_TEXT_ENCODER_URL is set.
# Callers keep keyword and spelling search on Unavailable, so an encoder that is off, slow or wrong never
# blocks a reply. Vectors are unit length, so a dot product is the cosine similarity.
class Plugent::Assistant::TextEncoder
  VERSION = 'multilingual-e5-small-ca456c06-mean-v1'
  DIMENSIONS = 384
  MAX_TEXTS = 32
  MAX_TEXT_CHARS = 4000
  QUERY_TIMEOUT = 1.5
  PASSAGE_TIMEOUT = 10.0
  # Shares of one call's time budget, so the whole call ends within it.
  CONNECT_SHARE = 0.3
  WRITE_SHARE = 0.2
  READ_SHARE = 0.5
  class Unavailable < StandardError; end

  def self.configured?
    ENV['PLUGENT_TEXT_ENCODER_URL'].present?
  end

  # One buyer query. Pass the time left in the turn when it is shorter than the default.
  def query(text, timeout: QUERY_TIMEOUT)
    embed('/embed/query', [text], timeout).first
  end

  # Public record text for indexing, in the order given.
  def passages(texts, timeout: PASSAGE_TIMEOUT)
    embed('/embed/passage', texts, timeout)
  end

  private

  def embed(path, texts, timeout)
    cleaned = clean(texts)
    raise Unavailable unless timeout.to_f.positive?

    response = post_json(endpoint(path), JSON.generate(texts: cleaned), timeout.to_f)
    raise Unavailable unless response.is_a?(Net::HTTPOK) && response.body.bytesize <= cleaned.size * 16.kilobytes

    vectors(JSON.parse(response.body), cleaned.size)
  rescue JSON::ParserError, URI::InvalidURIError, IOError, SystemCallError, SocketError, Timeout::Error, OpenSSL::SSL::SSLError
    raise Unavailable
  end

  def clean(texts)
    cleaned = Array(texts).map { |text| text.to_s.squish.first(MAX_TEXT_CHARS) }
    raise ArgumentError, 'texts must be 1 to 32 non-blank strings' unless cleaned.size.between?(1, MAX_TEXTS) && cleaned.none?(&:empty?)

    cleaned
  end

  def vectors(payload, count)
    list = payload['embeddings'] if payload.is_a?(Hash) && payload['version'] == VERSION
    raise Unavailable unless list.is_a?(Array) && list.size == count && list.all? { |vector| valid_vector?(vector) }

    list
  end

  def endpoint(path)
    uri = URI.parse(ENV.fetch('PLUGENT_TEXT_ENCODER_URL', ''))
    raise Unavailable unless uri.is_a?(URI::HTTP) && uri.host && uri.userinfo.nil?

    uri.path = "#{uri.path.delete_suffix('/')}#{path}"
    uri
  end

  def post_json(uri, body, timeout)
    request = Net::HTTP::Post.new(uri, 'Content-Type' => 'application/json')
    request.body = body
    http = Net::HTTP.new(uri.host, uri.port, nil)
    http.use_ssl = uri.scheme == 'https'
    http.open_timeout = timeout * CONNECT_SHARE
    http.write_timeout = timeout * WRITE_SHARE
    http.read_timeout = timeout * READ_SHARE
    http.max_retries = 0
    http.request(request)
  end

  def valid_vector?(vector)
    vector.is_a?(Array) && vector.length == DIMENSIONS && vector.all? { |value| valid_component?(value) } &&
      (0.99..1.01).cover?(vector.sum { |value| value * value })
  end

  def valid_component?(value)
    value.is_a?(Numeric) && value.finite? && value.abs <= 1
  end
end
