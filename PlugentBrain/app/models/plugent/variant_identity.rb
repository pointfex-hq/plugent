# frozen_string_literal: true

class Plugent::VariantIdentity < ApplicationRecord
  self.table_name = 'plugent.variant_identities'

  def approve!(field, raw)
    key = field.storage_key
    value = field.decode(raw)
    if field.definition['kind'] == 'axis'
      raise ArgumentError if value.is_a?(Hash) || value == ''

      options[key] = value.to_s
      approvals["reviewed:#{key}"] = true
    elsif field.definition['kind'] == 'attribute'
      attributes_by_key[key] = value
    else
      raise ArgumentError
    end
    approvals[key] = field.value_revision
    save!
  end

  def project_attributes(item, definitions)
    attributes_by_key.select do |key, value|
      field = definitions[key]
      next false unless field && approvals[key] == field.value_revision
      next false if value == '' || value.is_a?(Hash)

      visible?(field, item)
    end
  end

  def ordered_options
    options.slice(*option_order).merge(options)
  end

  def verify_review!(key, previous)
    raise ArgumentError if approvals["reviewed:#{key}"] && previous[key] != options[key]
  end

  def capture!(variant, reviewed: [])
    previous = options || {}
    self.options = variant.options
    self.option_order = variant.options.keys
    capture_approvals(previous, reviewed)
    save!
  end

  def capture_approvals(previous, reviewed)
    fields = Plugent::ShopField.where(account_id: account_id, storage_key: options.keys)
    fields.each do |field|
      key = field.storage_key
      if reviewed.include?(key)
        approvals[key] = field.value_revision
        next
      end
      verify_review!(key, previous)
      next if approvals.key?(key)

      approvals[key] = !previous.key?(key) && field.publication == 'published' ? field.value_revision : 0
    end
  end

  def project(item, definitions)
    options.each_with_object({}) do |(key, raw), result|
      field = definitions[key]
      if field
        next unless approved_axis?(field, item)

        value = field.decode(raw)
        result[key] = value.to_s if scalar?(value)
      elsif Plugent::CatalogueFields::PUBLIC_VARIANT_OPTIONS.include?(key) && raw.present?
        result[key] = raw
      end
    end
  end

  def scalar?(value)
    !value.is_a?(Hash) && value != ''
  end

  def approved_axis?(field, item)
    key = field.storage_key
    legacy = Plugent::CatalogueFields::PUBLIC_VARIANT_OPTIONS.include?(key)
    return false unless legacy || field.definition['kind'] == 'axis'
    return false unless approvals[key] == field.value_revision || (legacy && field.value_revision == 1)

    visible?(field, item)
  end

  def visible?(field, item)
    field.publication == 'published' && field.definition['uses'].include?('display') &&
      Plugent::ShopFieldRegistry.applies?(field, item, variant: variant_record)
  end

  def variant_record
    @variant_record ||= Plugent::CatalogueVariant.find_by!(account_id: account_id, id: variant_id)
  end

  def self.refresh!(account, item_id)
    item = Plugent::CatalogueItem.find_by!(account_id: account, id: item_id)
    variants = Plugent::CatalogueVariant.where(account_id: account, catalogue_item_id: item_id)
    identities = where(account_id: account, variant_id: variants.select(:id))
    definitions = Plugent::ShopField.where(account_id: account).index_by(&:storage_key)
    attributes = identities.to_h { |identity| [identity.variant_id, identity.project_attributes(item, definitions)] }
    projections = identities.to_h { |identity| [identity.variant_id, identity.project(item, definitions)] }
    publish(variants, projections, attributes)
  end

  def self.publish(variants, projections, attributes)
    projections.group_by { |_id, options| fingerprint(options) }.each_value do |rows|
      rows.each do |id, options|
        projection = rows.one? ? options : {}
        # Update the public projection only. Running save callbacks would replace the private identity.
        values = { options: projection, published_fields: projection.empty? ? {} : attributes.fetch(id) }
        variants.where(id: id).where.not(values).update_all(values) # rubocop:disable Rails/SkipsModelValidations
      end
    end
  end

  def self.fingerprint(options)
    options.map { |k, v| [k == 'color' ? 'colour' : k, v.unicode_normalize(:nfkc).tr('০১২৩৪৫৬৭৮৯', '0123456789').downcase.squish] }.sort
  end
end
