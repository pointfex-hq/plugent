# frozen_string_literal: true

module Plugent::ImportVariantRows
  def self.group(rows, bad_groups, &)
    groups = rows.group_by { |number, attrs| attrs.delete('parent_ref').presence || number }
    groups.filter_map do |parent, entries|
      combine(entries, bad_groups.include?(parent), &)
    end
  end

  def self.combine(entries, invalid, &)
    number, attrs = entries.first
    variants = entries.filter_map { |_row, values| values.delete('variant') }
    if invalid || !compatible?(entries, variants)
      entries.map(&:first).each(&)
      return
    end
    if variants.any?
      attrs['variants'] = variants
      attrs['source_rows'] = row_numbers(entries)
    end
    [number, attrs]
  end

  def self.row_numbers(entries)
    entries.map(&:first)
  end

  def self.compatible?(entries, variants)
    return true if entries.one?
    return false unless variants.size == entries.size && variants.size <= 50
    return false unless entries.map(&:last).uniq.one?

    unique_options?(variants)
  end

  def self.unique_options?(variants)
    return false unless variants.map { |v| v.fetch('options').keys.sort }.uniq.one?

    variants.map { |variant| Plugent::VariantIdentity.fingerprint(variant.fetch('options')) }.uniq.size == variants.size
  end
end
