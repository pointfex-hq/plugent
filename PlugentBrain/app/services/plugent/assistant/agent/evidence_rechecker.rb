# frozen_string_literal: true

class Plugent::Assistant::Agent::EvidenceRechecker
  def valid?(context:, sources:)
    records = normalize_sources(sources)
    return true if records.empty?

    context.with_read_access do |account|
      grouped = records.group_by { |source| source[:kind] }
      grouped.all? { |kind, entries| valid_group?(account.id, kind, entries) }
    end
  end

  private

  def normalize_sources(sources)
    Array(sources).filter_map do |source|
      next unless source.is_a?(Hash)

      symbolized = source.symbolize_keys
      symbolized if symbolized[:kind].present?
    end
  end

  def valid_group?(account_id, kind, entries)
    case kind
    when 'catalogue_item' then valid_items?(account_id, entries)
    when 'variant' then valid_variants?(account_id, entries)
    when 'business_setting' then valid_settings?(account_id, entries)
    when 'faq' then valid_knowledge?(account_id, entries)
    else false
    end
  end

  def valid_items?(account_id, entries)
    rows = Plugent::CatalogueItem.where(account_id: account_id, status: 'visible', id: entries.pluck(:id)).index_by(&:id)
    revisions_match?(rows, entries)
  end

  def valid_variants?(account_id, entries)
    variants = Plugent::CatalogueVariant.where(account_id: account_id, id: entries.pluck(:id)).index_by(&:id)
    return false unless revisions_match?(variants, entries)

    item_ids = variants.values.map(&:catalogue_item_id).uniq
    visible_count = Plugent::CatalogueItem.where(account_id: account_id, status: 'visible', id: item_ids).count
    visible_count == item_ids.size
  end

  def valid_settings?(account_id, entries)
    setting = Plugent::BusinessSetting.find_by(account_id: account_id)
    setting.present? && entries.all? { |entry| setting.id == entry[:id] && setting.revision == entry[:revision] }
  end

  def valid_knowledge?(account_id, entries)
    rows = Plugent::KnowledgeEntry.eligible_for_assistant(account_id).where(id: entries.pluck(:id)).index_by(&:id)
    revisions_match?(rows, entries)
  end

  def revisions_match?(rows, entries)
    entries.all? do |entry|
      record = rows[entry[:id]]
      record.present? && record.revision == entry[:revision]
    end
  end
end
