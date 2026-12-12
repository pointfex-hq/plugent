# frozen_string_literal: true

require 'vips'

module Plugent::CatalogueImageBytes
  MAX_BYTES = 5.megabytes
  MAX_PIXELS = 12_000_000
  MAX_DIMENSION = 6_000

  def self.from_upload(upload)
    raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_image') unless upload.is_a?(ActionDispatch::Http::UploadedFile)

    limit! if upload.size > MAX_BYTES

    encode(upload.read(MAX_BYTES))
  end

  def self.encode(bytes)
    image = decode(bytes.b)
    validate_dimensions!(image)
    raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_image') if image.get_typeof('n-pages').positive? && image.get('n-pages') > 1

    normalized = image.autorot.write_to_buffer('.webp', strip: true)
    limit! if normalized.bytesize > MAX_BYTES

    normalized
  rescue Vips::Error
    raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_image')
  end

  def self.decode(bytes)
    case bytes
    when /\A\xff\xd8\xff/n
      Vips::Image.jpegload_buffer(bytes, access: :sequential, fail_on: :warning)
    when /\A\x89PNG\r\n\x1a\n/n
      Vips::Image.pngload_buffer(bytes, access: :sequential, fail_on: :warning)
    when /\ARIFF.{4}WEBP/mn
      Vips::Image.webpload_buffer(bytes, access: :sequential, fail_on: :warning)
    else
      raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_image')
    end
  end

  def self.validate_dimensions!(image)
    limit! if image.width > MAX_DIMENSION || image.height > MAX_DIMENSION || (image.width * image.height) > MAX_PIXELS
  end

  def self.limit!
    raise Plugent::RequestError.new(:content_too_large, 'image_limit')
  end

  private_class_method :encode, :decode, :validate_dimensions!, :limit!
end
