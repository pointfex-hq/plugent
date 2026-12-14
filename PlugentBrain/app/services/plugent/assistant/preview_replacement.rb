# frozen_string_literal: true

module Plugent::Assistant::PreviewReplacement
  module_function

  def parse(input, allowed:)
    return unless input

    previous = input['previous_text'] if input.is_a?(Hash)
    unless allowed && previous.is_a?(String) && previous.valid_encoding? && previous.length.between?(1, 2000)
      raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_fields', ['replacement'])
    end

    { id: yield(input['turn_id']), previous_text: previous, digest: digest_text(previous) }
  end

  def text_and_digest(text, photo, prior)
    text = [prior.fetch(:previous_text), text].join("\n") if prior
    raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_fields', ['text']) if text.length > 2000

    [text, digest_text(photo ? "#{text}\0#{Digest::SHA256.hexdigest(photo)}" : text)]
  end

  def digest_text(text)
    OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base, text)
  end
end
