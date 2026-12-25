# frozen_string_literal: true

# Continuations are offsets in a fresh scoped read, never a cache of earlier tool results.
class Plugent::Assistant::Tools::DetailPage
  LIMIT = Plugent::Assistant::Tools::GetProductDetails::MAX_PAYLOAD_BYTES
  attr_reader :variant_offset

  def initialize(response, item, arguments, recover_fields: false, names: {})
    @response = response
    @data = response.dig(:data, :item)
    @labels = @data.fetch(:field_labels, {})
    requested = Array(arguments['fields'])
    @fields = @data[:custom_fields].select do |key, _|
      requested.empty? || requested.include?(key) || requested.include?(@labels[key])
    end
    select_public_fields(requested, names) if recover_fields && requested.any?
    @data[:partial_read] = true if arguments.key?('cursor') || @fields.size < @data[:custom_fields].size
    @description = item.description.to_s
    @cursor = arguments['cursor']
    @item = item
    @arguments = arguments
  end

  def apply(variants)
    @field_offset = @text_offset = @variant_offset = 0
    if @cursor
      match = @cursor.match(/\A#{identity}:(\d{1,3}):(\d{1,4}):(\d{1,2})\z/)
      return false unless match

      @field_offset, @text_offset, @variant_offset = match.captures.map(&:to_i)
      return false if @field_offset > @fields.size || @text_offset > @description.size || @variant_offset > @data[:total_variants]
    end
    @start = [@field_offset, @text_offset]
    @data[:custom_fields] = {}
    @data[:field_labels] = {} if @data.key?(:field_labels)
    @data[:description] = ''
    # Reserve the first option so a long description cannot starve variant lookups.
    @budget = LIMIT - 150
    @budget -= variants[@variant_offset].to_json.bytesize if variants[@variant_offset]
    pack_fields
    pack_description if @field_offset == @fields.size
    finish(0)
    true
  end

  def progress?(count)
    !@data[:next_cursor] || count.positive? || @start != [@field_offset, @text_offset]
  end

  def finish(count)
    @data[:fields_complete] = @field_offset == @fields.size
    @data[:description_complete] = @text_offset == @description.length
    if !@data[:fields_complete] || !@data[:description_complete] || @data[:variants_truncated]
      @data[:next_cursor] = [identity, @field_offset, @text_offset, @variant_offset + count].join(':')
    else
      @data.delete(:next_cursor)
    end
  end

  private

  def select_public_fields(requested, names)
    matching = Plugent::Assistant::Tools::TextMatching
    keys = @data[:custom_fields].keys
    resolved = requested.filter_map do |name|
      next name if keys.include?(name)

      value = matching.normalize(name)
      matches = keys.select { |key| [key, names[key], @labels[key]].compact.any? { |label| matching.normalize(label) == value } }
      matches.first if matches.one?
    end
    @data[:requested_fields_unmatched] = true if resolved.size < requested.size
    @fields = resolved.empty? ? @data[:custom_fields] : @data[:custom_fields].slice(*resolved)
  end

  def identity
    @identity ||= begin
      revision = Plugent::PublicationVersion.find_by(account_id: @item.account_id)&.published_version
      Digest::SHA256.hexdigest([@item.account_id, @item.id, @item.revision, revision, @arguments.except('cursor').sort].to_json).first(24)
    end
  end

  def pack_fields
    @fields.drop(@field_offset).each do |key, value|
      @data[:custom_fields][key] = value
      @data[:field_labels][key] = @labels[key] if @labels.key?(key)
      if @response.to_json.bytesize > @budget
        @data[:custom_fields].delete(key)
        @data[:field_labels]&.delete(key)
        break
      end
      @field_offset += 1
    end
  end

  def pack_description
    remaining = @description[@text_offset, 1200]
    available = @budget - @response.to_json.bytesize
    length = (0..remaining.length).bsearch { |n| remaining.first(n).to_json.bytesize > available }
    @data[:description] = remaining.first(length ? [length - 1, 0].max : remaining.size)
    @text_offset += @data[:description].size
  end
end
