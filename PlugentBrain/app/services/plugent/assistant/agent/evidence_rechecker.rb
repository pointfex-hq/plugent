# frozen_string_literal: true

class Plugent::Assistant::Agent::EvidenceRechecker
  DELIVERY_FEE_FIELDS = %w[delivery_fee_bdt delivery_fee_inside_dhaka_bdt delivery_fee_outside_dhaka_bdt].freeze

  def valid?(context:, sources:, dependencies: nil)
    records = normalize_sources(sources)
    deps = normalize_dependencies(dependencies, records)
    return true if records.empty? && deps.empty?

    context.with_read_access { |account| valid_sources_and_deps?(account.id, records, deps) }
  rescue ActiveRecord::ActiveRecordError
    false
  end

  # Hold a short shared lock through the Redis acceptance script. All source
  # triggers and the publisher take the exclusive counterpart before commit.
  def admit(context:, sources:, dependencies:)
    records = normalize_sources(sources)
    deps = normalize_dependencies(dependencies, records)
    context.with_read_access do |account|
      key = ApplicationRecord.connection.quote("plugent.publication/#{account.id}")
      ApplicationRecord.connection.execute("SELECT pg_advisory_xact_lock_shared(hashtextextended(#{key}, 0))")
      next false unless valid_sources_and_deps?(account.id, records, deps)

      yield
      true
    end
  end

  private

  def valid_sources_and_deps?(account_id, records, deps)
    grouped = records.group_by { |source| source[:kind] }
    grouped.all? { |kind, entries| valid_group?(account_id, kind, entries) } &&
      deps.all? { |dep| valid_dependency?(account_id, dep) }
  end

  def normalize_dependencies(dependencies, records)
    supplied = Array(dependencies).filter_map { |dep| dep.stringify_keys if dep.is_a?(Hash) }
    supplied + legacy_fee_dependencies(records).reject { |dependency| supplied.include?(dependency) }
  end

  def legacy_fee_dependencies(records)
    return [] unless records.any? { |source| delivery_fee_source?(source) }

    item_ids = records.filter_map { |source| source[:id] if source[:kind] == 'catalogue_item' }.uniq
    [{ 'kind' => 'delivery_policy_absent', 'item_ids' => item_ids }]
  end

  def delivery_fee_source?(source)
    source[:kind] == 'business_setting' && Array(source[:fields_used]).map(&:to_s).intersect?(DELIVERY_FEE_FIELDS)
  end

  def valid_dependency?(account_id, dep)
    case dep['kind']
    when 'delivery_policy_absent'
      Plugent::Assistant::DeliveryPolicyEligibility.unconditional_fee_allowed?(account_id: account_id, item_ids: dep['item_ids'])
    when 'cart_offer'
      return false unless Plugent::Money.valid?(dep['subtotal'])

      offer = Plugent::Assistant::CartOffer.current(account_id, BigDecimal(dep['subtotal']))
      offer.dig(:source, :id) == dep['id'] && !!offer[:unresolved] == dep['unresolved']
    when 'knowledge_window'
      dep['until'].is_a?(Numeric) && Time.current.to_f < dep['until']
    when 'publication_version'
      return false unless dep['version'].is_a?(Integer) && dep['version'] >= 0

      (Plugent::PublicationVersion.find_by(account_id: account_id)&.version || 0) == dep['version']
    else
      false
    end
  end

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
    rows = Plugent::Facts.source::CatalogueItem.where(account_id: account_id, status: 'visible', id: entries.pluck(:id)).index_by(&:id)
    revisions_match?(rows, entries)
  end

  def valid_variants?(account_id, entries)
    variants = Plugent::Facts.source::CatalogueVariant.where(account_id: account_id, id: entries.pluck(:id)).index_by(&:id)
    return false unless revisions_match?(variants, entries)

    item_ids = variants.values.map(&:catalogue_item_id).uniq
    visible_count = Plugent::Facts.source::CatalogueItem.where(account_id: account_id, status: 'visible', id: item_ids).count
    visible_count == item_ids.size
  end

  def valid_settings?(account_id, entries)
    setting = Plugent::Facts.source::BusinessSetting.find_by(account_id: account_id)
    setting.present? && entries.all? { |entry| setting.id == entry[:id] && setting.revision == entry[:revision] }
  end

  def valid_knowledge?(account_id, entries)
    source = Plugent::Facts.source
    items = source::CatalogueItem.visible_to_assistant(account_id).select(:id)
    variants = Plugent::KnowledgeScope.current(source::KnowledgeEntry.where(account_id: account_id, catalogue_item_id: items), variant_id: :any)
    rows = source::KnowledgeEntry.eligible_for_assistant(account_id).or(variants).where(id: entries.pluck(:id)).index_by(&:id)
    return false if rows.values.any? do |row|
      !Plugent::Assistant::CartOffer.valid?(row) &&
        Plugent::Assistant::Agent::DirectReplyBoundary.protected_claim?([row.title, row.body].join(' '))
    end

    revisions_match?(rows, entries)
  end

  def revisions_match?(rows, entries)
    entries.all? do |entry|
      record = rows[entry[:id]]
      record.present? && record.revision == entry[:revision]
    end
  end
end
