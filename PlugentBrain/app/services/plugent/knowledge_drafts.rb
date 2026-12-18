# frozen_string_literal: true

class Plugent::KnowledgeDrafts
  MAX_BYTES = 8_000
  Result = Data.define(:drafts, :manual_fallback)

  # Owner uploads must never use a buyer-chat permit, provider or retry budget.
  def initialize(account_id:, actor:)
    @account_id = account_id
    @actor = actor
  end

  def call(text, manual: false)
    Plugent::ShopContext.with(account_id: @account_id, actor: @actor, owner: true) do |account|
      catalogue = Plugent::CatalogueItem.visible_to_assistant(account.id)
      drafts = Plugent::KnowledgeText.items(text).map { |excerpt| draft(excerpt, catalogue) }
      Result.new(drafts: drafts, manual_fallback: !manual && drafts.any? { |row| !row[:private_entry] })
    end
  end

  private

  def draft(text, catalogue)
    timed = Plugent::KnowledgeText.timed?(text)
    flags = []
    flags << 'ambiguous_date' if timed
    flags << 'ambiguous_amount' if Plugent::KnowledgeText::AMOUNT.match?(text) && Plugent::KnowledgeText.numbers(text).any?
    row = { original: text, title: text.truncate(200), body: text, kind: 'other', active: false,
            private_entry: Plugent::KnowledgeText.private?(text), timed_offer: timed, review_flags: flags }
    resolve_product(row, catalogue) unless row[:private_entry]
    row
  end

  def resolve_product(row, catalogue)
    codes = row[:original].scan(/\b[A-Z][A-Z0-9]*(?:-[A-Z0-9]+)+\b/).uniq
    return if codes.empty?

    row[:scope_hint] = codes.join(', ')
    item = catalogue.find_by(normalized_sku: codes.first.downcase) if codes.one?
    row[:catalogue_item_id] = item.id if item
    row[:review_flags] << 'ambiguous_product' unless item
  end
end
