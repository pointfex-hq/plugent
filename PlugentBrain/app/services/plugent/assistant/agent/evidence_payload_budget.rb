# frozen_string_literal: true

class Plugent::Assistant::Agent::EvidencePayloadBudget
  def self.build_ref(kind, sources)
    record = sources.last
    parts = [kind, record[:kind], record[:id], "r#{record[:revision]}"]
    parts.push("item#{sources.first[:id]}", "r#{sources.first[:revision]}") if record[:kind] == 'variant'
    (parts << SecureRandom.hex(6)).join(':')
  end

  def self.ambiguous_variants?(item, matched)
    return false if matched.empty?
    return true if item[:variant_query_applied] && (matched.many? || item[:variants_truncated])

    item[:variants_truncated] == true && matched.many?
  end

  def self.fit(payload:, candidates:, byte_limit:, flags: {})
    enriched = apply_flags(payload, flags)
    return fit_or_reject(enriched, [], byte_limit) if candidates.empty?

    with_claims = enriched.merge(claims: candidates.map(&:claim))
    return [with_claims, candidates] if fits?(with_claims, byte_limit)

    fit_without_ambiguous_variants(enriched, candidates, byte_limit)
  end

  def self.apply_flags(payload, flags)
    active = flags.select { |_key, enabled| enabled }
    active.empty? ? payload : payload.merge(active)
  end

  def self.fit_without_ambiguous_variants(enriched, candidates, byte_limit)
    variant_ids = candidates.filter_map { |fact| fact.claim['id'] if fact.claim.key?('item_id') }.uniq
    return [{ ok: false, error: 'tool_result_too_large' }, []] unless variant_ids.many?

    item_only = candidates.reject { |fact| fact.claim.key?('item_id') }
    trimmed = enriched.merge(variant_clarification_required: true)
    trimmed = trimmed.merge(claims: item_only.map(&:claim)) if item_only.any?
    fit_or_reject(trimmed, item_only, byte_limit)
  end

  def self.fit_or_reject(payload, kept_candidates, byte_limit)
    fits?(payload, byte_limit) ? [payload, kept_candidates] : [{ ok: false, error: 'tool_result_too_large' }, []]
  end

  def self.fits?(payload, byte_limit)
    JSON.generate(payload).bytesize <= byte_limit
  end

  private_class_method :apply_flags, :fit_without_ambiguous_variants, :fit_or_reject, :fits?
end
