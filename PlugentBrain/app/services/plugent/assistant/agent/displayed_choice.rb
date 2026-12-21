# frozen_string_literal: true

# Resolve ordinals only against a list in a winning displayed answer, never search candidates.
class Plugent::Assistant::Agent::DisplayedChoice
  ORDINALS = [
    /\b(?:first|1st)\s+(?:one|item|option|product|ta)\b|প্রথম(?:টা|টি)|prothom(?:ta|\s+ta)/i,
    /\b(?:second|2nd)\s+(?:one|item|option|product|ta)\b|দ্বিতী(?:য়|য়)(?:টা|টি)|ditiyo(?:ta|\s+ta)/i,
    /\b(?:third|3rd)\s+(?:one|item|option|product|ta)\b|তৃতী(?:য়|য়)(?:টা|টি)|tritiyo(?:ta|\s+ta)/i
  ].freeze
  OTHER = /\b(?:the\s+)?other\s+one\b|অন্য(?:টা|টি)|onno(?:ta|\s+ta)/i
  NEGATED = /\b(?:not|neither|don['’]?t)\b|নয়|নয়|না(?:\s|[।.!?]|$)/i

  attr_reader :item_id

  def initialize(message, state)
    data = state.to_h.deep_stringify_keys
    text = message.to_s.unicode_normalize(:nfkc)
    positions = ORDINALS.each_index.select { |index| ORDINALS[index].match?(text) }
    other = OTHER.match?(text)
    @requested = positions.any? || other
    return unless @requested && !NEGATED.match?(text) && valid_list?(data['displayed_items'])

    @item_id = resolve(data, positions, other)
  end

  def requested? = @requested
  def allows?(id) = !requested? || (@item_id.present? && @item_id == id)

  private

  def valid_list?(items)
    items.is_a?(Array) && items.size.between?(1, 3) &&
      items.all? { |item| item.is_a?(Hash) && item['id'].is_a?(Integer) && item['id'].positive? } &&
      items.pluck('id').uniq.size == items.size
  end

  def resolve(data, positions, other)
    items = data.fetch('displayed_items')
    if positions.one? && !other
      items.dig(positions.first, 'id')
    elsif positions.empty? && other
      other_item(items, data.dig('selected_item', 'id'))
    end
  end

  def other_item(items, selected)
    return unless items.size == 2 && items.pluck('id').include?(selected)

    items.find { |item| item['id'] != selected }.fetch('id')
  end
end
