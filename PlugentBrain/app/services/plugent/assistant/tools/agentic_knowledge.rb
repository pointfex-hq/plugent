# frozen_string_literal: true

class Plugent::Assistant::Tools::AgenticKnowledge < Plugent::Assistant::Tools::SearchShopKnowledge
  MAX_SCAN = nil
  SCHEMA = Plugent::Assistant::Tools::SearchShopKnowledge::SCHEMA.deep_merge(
    properties: {
      offset: { type: 'integer', minimum: 0, maximum: 2_147_483_647 },
      body_offset: { type: 'integer', minimum: 0, maximum: 7999 }
    }
  ).freeze

  private

  def result_page(ranked, arguments, limit, item, variant, capped)
    offset = arguments.fetch('offset', 0)
    start = arguments.fetch('body_offset', 0)
    selected = ranked.slice(offset, start.positive? ? 1 : limit) || []
    complete = !capped && offset.zero? && start.zero? && ranked.size <= limit
    response = build_response(selected, item, variant, coverage_complete: complete)
    data = response[:data]
    data.merge!(offset: offset, total_matches: (ranked.size unless capped), ranked_count: ranked.size, scan_complete: !capped)
    data[:scope] = { item_id: item&.id, variant_id: variant&.id }.compact
    data[:next_offset] = offset + selected.size if offset + selected.size < ranked.size
    data[:entries].each_with_index do |entry, index|
      body = selected[index].body
      entry[:offset] = offset + index
      entry[:body] = body.slice(start, 800).to_s
      entry[:body_offset] = start
      entry[:next_body_offset] = start + 800 if start + 800 < body.length
      entry[:body_complete] = start.zero? && body.length <= 800
      data[:coverage_complete] = false unless entry[:body_complete]
    end
    [selected, response]
  end
end
