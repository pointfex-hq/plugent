# frozen_string_literal: true

class Plugent::KnowledgeDrafts
  MAX_BYTES = 8_000
  MAX_ENTRIES = 8
  BUDGET_MICRO_BDT = 272_000
  SCOPES = %w[shop category product].freeze
  FLAGS = %w[ambiguous_product ambiguous_amount ambiguous_date].freeze
  PRIVATE = /
    [\w.+-]+@[\w.-]+\.[a-z]{2,}|(?:\+?880|0)1[3-9][\s\d-]{8,}|\b(?:supplier|wholesale|cost\s+price|margin|private|password|secret)\b|
    সরবরাহকারী|পাইকারি|ক্রয়মূল্য|ক্রয়মূল্য|নিজস্ব\s+খরচ|ব্যক্তিগত|পাসওয়ার্ড
  /ix
  TIMED = /\boffer\b|\bdiscount\b|\bsale ends\b|অফার|ছ[াড়ড়]+/i

  def initialize(account_id:, actor:, provider: Plugent::Assistant::ProviderRouter.configured, budget: Plugent::Assistant::ReplyBudget.new)
    @account_id = account_id
    @actor = actor
    @provider = provider
    @budget = budget
  end

  def call(text)
    return unless available?

    public_text, withheld = split_sensitive(text)
    private_drafts = withheld.map { |line| draft(line, private_entry: true) }
    return private_drafts if public_text.blank?

    proposals = suggest_public(public_text, Plugent::Assistant::Interpreter.language_for(text))
    resolve(proposals) + private_drafts if proposals
  end

  private

  def available?
    policy = Plugent::Assistant::PreviewPolicy.load(account_id: @account_id, actor: @actor)
    policy.eligible?(nil) && policy.model_enabled? && @provider.configured?
  end

  def suggest_public(text, language)
    return if @budget.reserve(@account_id, BUDGET_MICRO_BDT)

    response = @provider.call(facts: { text: text }, language: language, mode: :drafts)
    parse(response[:output], text)
  rescue Plugent::Assistant::ProviderAdapter::Error
    nil
  end

  def split_sensitive(text)
    chunks = text.split(/(?<=[।!?;])\s+|(?<=\.)\s+|\r?\n/).map(&:strip).reject(&:empty?)
    withheld, shareable = chunks.partition { |chunk| PRIVATE.match?(chunk.tr('০১২৩৪৫৬৭৮৯', '0-9')) }
    [shareable.join(' '), withheld]
  end

  def parse(output, source)
    return unless output.is_a?(String) && output.bytesize <= 12_000

    wrapper = JSON.parse(output)
    rows = draft_rows(wrapper)
    return unless rows

    rows if unique_excerpts?(rows, source)
  rescue JSON::ParserError
    nil
  end

  def unique_excerpts?(rows, source)
    excerpts = rows.filter_map { |row| row['excerpt'] if valid_row?(row, source) }
    excerpts.uniq.size == rows.size
  end

  def draft_rows(wrapper)
    return unless wrapper.is_a?(Hash) && wrapper.keys == ['drafts']

    rows = wrapper['drafts']
    rows if rows.is_a?(Array) && rows.size.between?(1, MAX_ENTRIES)
  end

  def valid_row?(row, source)
    return false unless row.is_a?(Hash) && row.keys.sort == %w[excerpt flags kind scope subject title]

    valid_excerpt?(row, source) && valid_scope?(row) &&
      Plugent::KnowledgeEntry::KINDS.include?(row['kind']) && valid_flags?(row['flags'])
  end

  def valid_excerpt?(row, source)
    excerpt, title = row.values_at('excerpt', 'title')
    bounded?(excerpt, MAX_BYTES) && source.include?(excerpt) && bounded?(title, 200) && excerpt.include?(title)
  end

  def valid_scope?(row)
    scope, subject = row.values_at('scope', 'subject')
    return false unless SCOPES.include?(scope) && bounded?(subject, 120, allow_empty: scope == 'shop')

    scope == 'shop' ? subject.empty? : row.fetch('excerpt').downcase.include?(subject.downcase)
  end

  def bounded?(value, max, allow_empty: false)
    value.is_a?(String) && value.bytesize <= max && (allow_empty || value.present?)
  end

  def valid_flags?(flags)
    flags.is_a?(Array) && flags.size <= FLAGS.size && (flags - FLAGS).empty?
  end

  def resolve(rows)
    Plugent::ShopContext.with(account_id: @account_id, actor: @actor, owner: true) do |account|
      catalogue = Plugent::CatalogueItem.where(account_id: account.id, status: 'visible')
      rows.map { |row| resolve_draft(row, catalogue) }
    end
  end

  def resolve_draft(row, catalogue)
    entry = draft(row.fetch('excerpt'), title: row.fetch('title'), kind: row.fetch('kind'))
    entry[:review_flags] |= row.fetch('flags')
    entry[:scope_hint] = row['subject'].presence
    scope = resolve_scope(row.fetch('scope'), row.fetch('subject'), catalogue)
    if scope
      entry.merge!(scope)
    else
      entry[:review_flags] |= ['ambiguous_product']
    end
    entry.delete(:catalogue_item_id) if entry[:review_flags].include?('ambiguous_product')
    entry
  end

  def resolve_scope(scope, original, catalogue)
    return {} if scope == 'shop'

    subject = original.unicode_normalize(:nfkc).squish.downcase
    return { category: subject } if scope == 'category' && catalogue.exists?(category: [original, subject])
    return if scope == 'category'

    matches = catalogue.where(normalized_sku: subject).or(catalogue.where(name: original)).limit(2).to_a
    { catalogue_item_id: matches.first.id } if matches.one?
  end

  def draft(excerpt, title: excerpt.truncate(200), kind: 'other', private_entry: false)
    flags = []
    flags << 'ambiguous_amount' if excerpt.match?(/(?:price|দাম|৳|stock|স্টক).{0,30}[0-9০-৯]/i)
    flags << 'ambiguous_date' if TIMED.match?(excerpt)
    { original: excerpt, title: title, body: excerpt, kind: kind, active: false, private_entry: private_entry,
      timed_offer: TIMED.match?(excerpt), review_flags: flags }
  end
end
