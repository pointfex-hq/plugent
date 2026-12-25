# frozen_string_literal: true

# One bounded first look. The buyer's words are search input, never parsed as filters.
class Plugent::Assistant::Agent::AgenticContext
  def initialize(limits, trace, &read)
    @trace = trace
    @read = read
    @remaining = [limits.max_tool_calls - 2, 0].max
    @bytes = [limits.max_tool_result_bytes * 2, 8192].min
    @data = {}
  end

  def gather(message, session)
    return if @remaining.zero? || !message.match?(/[[:alnum:]]/)

    text = message.strip
    query = text.first(120)
    keep(:query_shortened, true) if text.length > query.length
    capacity = [@remaining + 2, Plugent::Assistant::Tools::SearchCatalogue::MAX_LIMIT].min
    search = read('search_catalogue', 'query' => query, 'limit' => capacity)
    keep(:candidates, search)
    state = Plugent::Assistant::Agent::SessionContext.sanitize(session)
    selected = state.dig('selected_item', 'id')
    rows = Array(search&.dig(:items))
    candidates = rows.pluck(:id).compact.uniq
    # A capped query can still return a useful, small set of ranked candidates.
    broad = search&.dig(:next_offset) || candidates.size > @remaining - 1
    exact = rows.select { |row| row[:sku].to_s.casecmp?(text) }.pluck(:id)
    focus = exact.first if exact.one?
    focus ||= candidates.first if candidates.one? && !broad
    focus ||= selected if candidates.empty?
    keep(:knowledge, policies(text, focus, state))

    # Never spend the remaining budget on an arbitrary prefix of a large result.
    ids = broad && candidates.many? ? [focus || selected] : [focus, *candidates, selected]
    ids = ids.compact.uniq
    ids.each do |id|
      break if @remaining.zero? || @bytes < 256

      result = read('get_product_details', 'item_id' => id)
      next unless result && result[:found] && result.dig(:item, :id) == id

      break unless keep(:details, compact_item(result[:item]))
    end
    keep(:overview, read('list_catalogue_overview', {})) if (broad || search&.dig(:truncated)) && @bytes >= 256
    JSON.generate(@data) if @data.any?
  end

  private

  def policies(text, focus, state)
    args = { 'query' => text.first(160), 'limit' => Plugent::Assistant::Tools::SearchShopKnowledge::MAX_LIMIT }
    if focus
      args['item_id'] = focus
      variant = state['selected_variant']
      args['variant_id'] = variant['id'] if variant && variant['item_id'] == focus
    end
    read('search_shop_knowledge', args)
  end

  def read(name, args)
    return if @remaining.zero?

    @remaining -= 1
    @last_call = @trace.call_key(name, args)
    result = @read.call(name, args)
    result if result.is_a?(Hash)
  end

  # Display labels save repeated storage IDs. Keep original keys on collisions.
  def compact_item(item)
    labels = item.fetch(:field_labels, {})
    fields = item.fetch(:custom_fields, {})
    named = fields.transform_keys { |key| labels[key].presence || key }
    return item if named.size != fields.size

    item.except(:field_labels).compact.merge(custom_fields: named)
  end

  # Keep complete pages, including their coverage and continuation metadata.
  def keep(key, value)
    return unless value

    size = JSON.generate(value).bytesize + key.to_s.bytesize + 8
    if size > @bytes
      @trace.allow_unshown_read(@last_call)
      return false
    end

    @bytes -= size
    if key == :details
      (@data[key] ||= []) << value
    else
      @data[key] = value
    end
    true
  end
end
