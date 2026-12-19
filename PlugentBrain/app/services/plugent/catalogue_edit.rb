# frozen_string_literal: true

class Plugent::CatalogueEdit
  CONTROLS = %w[publish confirm_zero field_revisions].freeze

  def initialize(item, attributes)
    @item = item
    @controls = attributes.extract!(*CONTROLS)
    @attributes = attributes
  end

  def prepare!(variant: nil)
    check_confirmation!
    check_private_text!(@attributes['description'], 'description')
    key = variant ? 'options' : 'custom_fields'
    values = @attributes[key]
    return [] unless values

    invalid!(key) unless values.is_a?(Hash)
    fields = Plugent::ShopField.where(account_id: @item.account_id, storage_key: values.keys).index_by(&:storage_key)
    invalid!(key) if (values.keys.grep(/\Af_[a-f0-9]{32}\z/) - fields.keys).any?
    check_legacy!(values, fields)
    fields.each_value { |field| validate_field!(field, values, variant) }
    fields.keys
  end

  private

  def check_legacy!(values, fields)
    public_keys = Plugent::CatalogueFields::PUBLIC_VARIANT_OPTIONS + ['assistant_aliases']
    ((values.keys & public_keys) - fields.keys).each { |key| check_private_text!(values[key], key) }
  end

  def check_zero!(amount)
    invalid!('confirm_zero') if amount && BigDecimal(amount).zero? && @controls['confirm_zero'] != true
  end

  def check_private_text!(value, key)
    return unless value.is_a?(String)

    text = value.unicode_normalize(:nfkc).gsub(/\p{Cf}/, '')
    guard = Plugent::Assistant::PreviewInput
    invalid!(key) if guard::CONTACT.match?(text) || guard::CREDENTIAL.match?(text)
  end

  def check_confirmation!
    check_zero!(@attributes['price_bdt'])
    return if @controls['publish'] == true

    invalid!('publish') if @attributes.fetch('status', @item.status) == 'visible'
  end

  def validate_field!(field, values, variant)
    key = field.storage_key
    verify_revision!(field)
    return if values[key].nil? && !variant

    invalid!(key) if field.publication == 'retired'
    invalid!(key) unless Plugent::ShopFieldRegistry.applies?(field, @item, variant: variant)
    validate_kind!(field, variant)
    check_private_text!(values[key], key) if field.publication == 'published'
    decode!(field, values, variant)
  end

  def verify_revision!(field)
    revisions = @controls['field_revisions']
    return if revisions.is_a?(Hash) && revisions[field.storage_key] == field.revision

    raise Plugent::RequestError.new(:conflict, 'stale_revision', ['field_revisions'])
  end

  def decode!(field, values, variant)
    key = field.storage_key
    decoded = field.decode(values[key])
    invalid!(key) if variant && (decoded.is_a?(Hash) || decoded == '')
    values[key] = variant ? decoded.to_s : decoded
  rescue ArgumentError
    invalid!(key)
  end

  def validate_kind!(field, variant)
    return if variant && Plugent::CatalogueFields::PUBLIC_VARIANT_OPTIONS.include?(field.storage_key)
    return if field.definition['kind'] == (variant ? 'axis' : 'attribute')

    invalid!(field.storage_key)
  end

  def invalid!(key)
    raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_fields', [key])
  end
end
