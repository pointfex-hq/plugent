# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Shop field registry', type: :model do
  let(:shop) { create(:account) }
  let(:item) { Plugent::CatalogueItem.create!(account: shop, kind: 'product', name: 'Thread', price_mode: 'quote') }

  it 'preserves distinct private identities during stock edits and blocks ambiguous projections' do
    rows = %w[A B].map do |lot|
      Plugent::CatalogueVariant.create!(account: shop, catalogue_item: item, options: { 'size' => 'L', 'lot' => lot })
    end
    expect(rows.map { |v| v.reload.options }).to eq([{}, {}])
    rows.first.update!(stock: 2)
    expect(rows.first.owner_options['lot']).to eq('A')
    rows.last.update!(options: { 'size' => 'XL', 'lot' => 'B' })
    expect(rows.first.reload.options).to eq('size' => 'L')
  end

  it 'retains number-like identifiers and withdraws publication when the meaning changes' do
    field = Plugent::ShopFieldRegistry.define!(shop, label: 'Thread code', meaning: 'Dye identifier', type: 'text')
    expect(field.decode('005')).to eq('005')
    field.update!(publication: 'published')
    field.update!(definition: field.definition.merge('meaning' => 'Supplier number'))
    expect(field.publication).to eq('draft')
    expect(field.revision).to eq(3)
  end

  it 'blocks equivalent digits and does not advertise the parent as a standalone item' do
    %w[৪২ 42].each do |size|
      Plugent::CatalogueVariant.create!(account: shop, catalogue_item: item, options: { 'size' => size })
    end
    context = double
    allow(context).to receive(:with_read_access).and_yield(shop)
    result = Plugent::Assistant::Tools::GetProductDetails.new.call(arguments: { 'item_id' => item.id }, context: context)
    expect(result.dig(:data, :item, :variants)).to eq([])
    expect(result.dig(:data, :item, :total_variants)).to be_positive
  end

  it 'distinguishes deliberate replacement from a stock-only update' do
    row = Plugent::CatalogueVariant.create!(account: shop, catalogue_item: item, options: { 'size' => 'M', 'lot' => 'K' })
    row.update!(options: { 'size' => 'M' })
    expect(row.owner_options).to eq('size' => 'M')
  end

  it 'withdraws values on a change of meaning and separates identical labels by shop' do
    field = Plugent::ShopFieldRegistry.define!(shop, label: 'Grade', meaning: 'Pulp', type: 'text', aliases: ['মান'])
    field.update!(publication: 'published')
    other = Plugent::ShopFieldRegistry.define!(create(:account), label: 'Grade', meaning: 'Climb', type: 'integer')
    expect(other.storage_key).not_to eq(field.storage_key)
    item.update!(custom_fields: { field.storage_key => '005', 'supplier' => 'private' })
    expect(Plugent::CatalogueFields.public_item_fields(item)).to eq(field.storage_key => '005')
    field.update!(definition: field.definition.merge('label' => 'Rating'))
    expect(item.reload.custom_fields[field.storage_key]).to eq('005')
    field.update!(definition: field.definition.merge('meaning' => 'Different'))
    expect(item.reload.custom_fields).to eq({})
    expect(item.owner_fields[field.storage_key]).to eq('005')
  end

  it 'refuses alias collisions and unapproved comparison units' do
    registry = Plugent::ShopFieldRegistry
    registry.define!(shop, label: 'Length', meaning: 'Length', type: 'decimal', unit: 'handspan', aliases: ['লম্বা'])
    expect { registry.define!(shop, label: 'লম্বা', meaning: 'Other', type: 'text') }.to raise_error(ActiveRecord::RecordInvalid)
    expect { registry.convert('10', from: 'handspan', to: 'mm') }.to raise_error(ArgumentError)
    expect { registry.convert('10', from: 'kg', to: 'mm') }.to raise_error(ArgumentError)
    expect(registry.convert('1.27', from: 'cm', to: 'mm')).to eq(BigDecimal('12.7'))
  end

  it 'requires review of previous values after a change in units or visibility' do
    field = Plugent::ShopFieldRegistry.define!(shop, label: 'Height', meaning: 'Clearance', type: 'decimal', unit: 'cm')
    field.update!(publication: 'published')
    key = field.storage_key
    item.update!(custom_fields: { key => '1.27' })
    field.update!(definition: field.definition.merge('unit' => 'm'))
    field.update!(publication: 'published')
    item.reload.update!(category: 'Other')
    expect(item.reload.custom_fields).to eq({})
    item.update!(custom_fields: item.owner_fields)
    expect(item.reload.custom_fields).to eq({})
    item.review_field!(field, revision: field.revision, value: '0.0127')
    expect(item.reload.custom_fields).to eq(key => '0.0127')
    expect { item.update!(custom_fields: { key => '1.27' }) }.to raise_error(ActiveRecord::RecordInvalid)
    expect(item.reload.custom_fields).to eq(key => '0.0127')
  end

  it 'protects legacy fields when withdrawn and retains private edits' do
    field = Plugent::ShopFieldRegistry.define!(shop, label: 'Shade', meaning: 'Code', type: 'text')
    field.update!(publication: 'published')
    # Simulate the legacy key allocated only by the populated migration.
    Plugent::ShopField.where(id: field.id).update_all(storage_key: 'shade') # rubocop:disable Rails/SkipsModelValidations
    field.reload
    item.update!(custom_fields: { 'shade' => '004' })
    field.update!(publication: 'private')
    expect(item.reload.owner_fields['shade']).to eq('004')
    item.update!(custom_fields: { 'shade' => '006' })
    expect(item.reload.custom_fields).to eq({})
    expect(item.owner_fields['shade']).to eq('006')
  end

  it 'projects a published new axis and withdraws it from all variants' do
    axis = Plugent::ShopFieldRegistry.define!(shop, label: 'Knurl', meaning: 'Texture', kind: 'axis', type: 'text')
    axis.update!(publication: 'published')
    opts = { axis.storage_key => 'Ring' }
    row = Plugent::CatalogueVariant.create!(account: shop, catalogue_item: item, options: opts)
    expect(row.options).to eq(opts)
    axis.update!(publication: 'private')
    expect(row.reload.options).to eq({})
    expect(row.owner_options).to eq(opts)
  end

  it 'binds an independently reviewed measurement to the actual child' do
    first, second = %w[S M].map do |size|
      Plugent::CatalogueVariant.create!(account: shop, catalogue_item: item, options: { 'size' => size })
    end
    field = Plugent::ShopFieldRegistry.define!(shop, label: 'Depth', type: 'decimal', unit: 'mm', meaning: 'Cut depth',
                                                     scope: 'variant', item_id: item.id, variant_id: first.id)
    field.update!(publication: 'published')
    first.review_field!(field, revision: field.revision, value: '1.08')
    expect(first.reload.published_fields).to eq(field.storage_key => '1.08')
    expect { second.review_field!(field, revision: field.revision, value: '1.08') }.to raise_error(ArgumentError)
    field.update!(publication: 'private')
    expect(first.reload.published_fields).to eq({})
  end

  it 'survives repeated partial writes without forgetting private data or reopening approval' do
    field = Plugent::ShopFieldRegistry.define!(shop, label: 'Length', type: 'decimal', unit: 'mm', meaning: 'Seam')
    field.update!(publication: 'published')
    key = field.storage_key
    old = { key => '0.0025' }
    item.update!(custom_fields: old.merge('supplier_x' => 'private'))
    field.update!(definition: field.definition.merge('meaning' => 'Hem'))
    field.update!(publication: 'published')
    [old, {}, old].each { |map| item.reload.update!(custom_fields: map) }
    expect(item.reload.custom_fields).to eq({})
    expect(item.owner_fields).to eq(old.merge('supplier_x' => 'private'))
    item.update!(custom_fields: { key => nil })
    expect(item.owner_fields).to eq('supplier_x' => 'private')
    item.update!(custom_fields: old)
    expect(item.reload.custom_fields).to eq({})
  end
end
