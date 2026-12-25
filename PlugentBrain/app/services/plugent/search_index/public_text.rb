# frozen_string_literal: true

# The public text embedded for meaning search. Only fields a buyer can already see: never private fields, costs,
# drafts or unpublished shop fields. Callers must be inside Plugent::Facts.published.
module Plugent::SearchIndex::PublicText
  MAX_CHARS = Plugent::Assistant::TextEncoder::MAX_TEXT_CHARS

  module_function

  def knowledge(entry)
    finish([entry.title, *Array(entry.aliases), entry.category, entry.body])
  end

  def item(item, variants)
    aliases = item.custom_fields['assistant_aliases'] if item.custom_fields.is_a?(Hash)
    options = variants.flat_map { |variant| Plugent::CatalogueFields.public_variant_options(variant.options).values }.uniq
    finish([item.name, item.category, item.description, *field_parts(item), (aliases if aliases.is_a?(String)), options.join(', ')])
  end

  def field_parts(item)
    definitions = Plugent::CatalogueFields.published_definitions(item, item.custom_fields.keys.select { |key| dynamic?(key) })
    Plugent::CatalogueFields.public_item_fields(item, definitions: definitions).map do |key, value|
      label = definitions[key]&.definition&.fetch('label') || key.humanize.downcase
      "#{label}: #{value}"
    end
  end

  def digest(text)
    Digest::SHA256.hexdigest(text)
  end

  def finish(parts)
    parts.map { |part| part.to_s.squish.sub(/[.।]\z/, '') }.compact_blank.join('. ').first(MAX_CHARS)
  end

  def dynamic?(key)
    key.to_s.match?(/\Af_[a-f0-9]{32}\z/)
  end
end
