# frozen_string_literal: true

class Plugent::KnowledgeDrafts
  MAX_BYTES = 8_000
  MODEL_ITEMS = 8
  BUDGET_MICRO_BDT = 272_000
  SCOPES = %w[shop category product].freeze
  FLAGS = %w[ambiguous_product ambiguous_amount ambiguous_date].freeze
  CONFIDENCE = %w[low medium high].freeze
  Result = Data.define(:drafts, :manual_fallback)

  def initialize(account_id:, actor:, provider: Plugent::Assistant::ProviderRouter.configured, budget: Plugent::Assistant::ReplyBudget.new)
    @account_id = account_id
    @actor = actor
    @provider = provider
    @budget = budget
  end

  def call(text, manual: false)
    scope = Plugent::Assistant::PreviewPolicy.load(account_id: @account_id, actor: @actor)
    entries = Plugent::KnowledgeText.items(text).each_with_index.to_h { |excerpt, index| [index + 1, excerpt] }
    public_items = entries.reject { |_id, excerpt| Plugent::KnowledgeText.private?(excerpt) }
    suggestions = try_model(public_items, text) if available?(scope, manual)
    Result.new(drafts: resolve(entries, suggestions || {}), manual_fallback: !manual && public_items.any? && suggestions.nil?)
  end

  private

  def available?(scope, manual)
    !manual && scope.eligible?(nil) && scope.model_enabled?
  end

  def try_model(items, original)
    return unless @provider.configured? && items.size.between?(1, MODEL_ITEMS)

    list = items.map do |id, text|
      { item_id: id, text: text, numbers: Plugent::KnowledgeText.numbers(text), dates: Plugent::KnowledgeText.dates(text) }
    end
    language = Plugent::Assistant::Interpreter.language_for(original)
    2.times do
      return if @budget.reserve(@account_id, BUDGET_MICRO_BDT)

      result = request_rows(list, language)
      return if result == :unavailable

      rows = parse(result, items)
      return rows if rows
    end
    nil
  end

  def request_rows(list, language)
    @provider.call(facts: { items: list }, language: language, mode: :drafts)[:output]
  rescue Plugent::Assistant::ProviderAdapter::Error => e
    :unavailable unless e.message == 'invalid_output'
  end

  def parse(output, items)
    return unless output.is_a?(String) && output.bytesize <= 18_000

    rows = draft_rows(JSON.parse(output), items.size)
    return unless rows&.all? { |row| valid_row?(row, items) }

    indexed = rows.index_by { |row| row.fetch('item_id') }
    indexed if indexed.keys.sort == items.keys.sort
  rescue JSON::ParserError
    nil
  end

  def draft_rows(wrapper, count)
    return unless wrapper.is_a?(Hash) && wrapper.keys == ['drafts']

    rows = wrapper.fetch('drafts')
    rows if rows.is_a?(Array) && rows.size == count
  end

  def valid_row?(row, items)
    keys = %w[confidence dates excerpt flags item_id kind numbers private_entry scope subject title]
    return false unless row.is_a?(Hash) && row.keys.sort == keys

    text = items[row['item_id']] if row['item_id'].is_a?(Integer)
    text && row['excerpt'] == text && valid_title?(row, text) && valid_scope?(row, text) && valid_metadata?(row, text)
  end

  def valid_title?(row, text)
    title = row['title']
    title.is_a?(String) && title.present? && title.length <= 200 && text.include?(title)
  end

  def valid_scope?(row, text)
    scope, subject = row.values_at('scope', 'subject')
    return false unless SCOPES.include?(scope) && subject.is_a?(String) && subject.length <= 120

    scope == 'shop' ? subject.empty? : subject.present? && text.downcase.include?(subject.downcase)
  end

  def valid_metadata?(row, text)
    Plugent::KnowledgeEntry::KINDS.include?(row['kind']) && CONFIDENCE.include?(row['confidence']) &&
      [true, false].include?(row['private_entry']) && valid_flags?(row['flags']) &&
      row['numbers'] == Plugent::KnowledgeText.numbers(text) && row['dates'] == Plugent::KnowledgeText.dates(text)
  end

  def valid_flags?(flags)
    flags.is_a?(Array) && (flags - FLAGS).empty? && flags.uniq == flags
  end

  def resolve(entries, suggestions)
    Plugent::ShopContext.with(account_id: @account_id, actor: @actor, owner: true) do |account|
      catalogue = Plugent::CatalogueItem.where(account_id: account.id, status: 'visible')
      entries.map { |id, text| resolve_draft(text, suggestions[id], catalogue) }
    end
  end

  def resolve_draft(text, proposal, catalogue)
    entry = draft(text, proposal)
    return entry if entry[:private_entry]

    scope, subject = proposed_scope(text, proposal)
    entry[:scope_hint] = subject.presence
    scope_attributes = resolve_scope(scope, subject, catalogue)
    entry.merge!(scope_attributes || {})
    entry[:review_flags] |= ['ambiguous_product'] unless scope_attributes
    entry
  end

  def proposed_scope(text, proposal)
    return proposal.values_at('scope', 'subject') if proposal && proposal['scope'] != 'shop'

    sku = text[/\b[A-Z][A-Z0-9]*(?:-[A-Z0-9]+)+\b/]
    sku ? ['product', sku] : ['shop', '']
  end

  def resolve_scope(scope, original, catalogue)
    return {} if scope == 'shop'

    subject = original.unicode_normalize(:nfkc).squish.downcase
    return { category: subject } if scope == 'category' && catalogue.exists?(category: [original, subject])
    return if scope == 'category'

    matches = catalogue.where(normalized_sku: subject).or(catalogue.where(name: original)).limit(2).to_a
    { catalogue_item_id: matches.first.id } if matches.one?
  end

  def draft(text, proposal)
    proposal ||= {}
    timed = Plugent::KnowledgeText::OFFER.match?(text)
    { original: text, title: proposal['title'] || text.truncate(200), body: text, kind: proposal.fetch('kind', 'other'),
      active: false, private_entry: Plugent::KnowledgeText.private?(text) || proposal['private_entry'] == true,
      timed_offer: timed, review_flags: review_flags(text, proposal, timed) }
  end

  def review_flags(text, proposal, timed)
    flags = Array(proposal['flags'])
    flags |= ['ambiguous_date'] if timed
    flags |= ['ambiguous_amount'] if Plugent::KnowledgeText::AMOUNT.match?(text) && Plugent::KnowledgeText.numbers(text).any?
    flags |= ['ambiguous_product'] if proposal['confidence'] == 'low' && proposal['scope'] != 'shop'
    flags
  end
end
