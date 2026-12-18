# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Mapped seller imports', type: :model do
  let(:shop) { create(:account) }
  let(:owner) { create(:user, account: shop, role: :administrator) }
  let(:importer) { Plugent::CatalogueImport.new(shop, owner) }
  let(:weight) { define_field('Weight', 'decimal', unit: 'kg', aliases: ['ওজন']) }
  let(:finish) { define_field('Finish', 'text', kind: 'axis') }
  let(:columns) do
    { 'name' => 'নাম', 'sku' => 'Code', 'kind' => 'Kind', 'price_mode' => 'Mode', 'price_bdt' => 'Rate',
      weight.storage_key => 'ওজন', finish.storage_key => 'Finish', 'parent_ref' => 'Group', 'skip_8' => 'Private' }
  end
  let(:csv) do
    <<~CSV
      নাম,Code,Kind,Mode,Rate,ওজন,Finish,Group,Private
      Reel,005,product,fixed,১২০,৭৫০ g,Matte,A,hidden-cost
      Reel,005,product,fixed,১২০,০.৭৫ kg,Gloss,A,hidden-cost
      Setup,090,service,quote,,,,,hidden-cost
      Wrong,001,product,fixed,50,3 ft,,,hidden-cost
    CSV
  end

  def define_field(label, type, **)
    field = Plugent::ShopFieldRegistry.define!(shop, label: label, type: type, meaning: label, **)
    field.update!(publication: 'published')
    field
  end

  it 'stages typed rows, groups explicit parents and never stores skipped cells' do
    mapping = columns
    expect(importer.inspect_headers(csv).fetch(:suggestions)['ওজন']).to eq(weight.storage_key)
    preview = importer.preview(csv, mapping: mapping)
    expect(Plugent::ImportPreview.last.attributes.to_json).not_to include('hidden-cost')
    result = importer.confirm(preview.fetch(:preview_id))
    expect(result['created_count']).to eq(2)
    reel = Plugent::CatalogueItem.find_by!(account: shop, sku: '005')
    expect(reel).to have_attributes(status: 'hidden', price_bdt: 120)
    expect(reel.owner_fields.fetch(weight.storage_key)).to eq('0.75')
    expect(Plugent::CatalogueVariant.where(catalogue_item: reel).count).to eq(2)
    expect(Plugent::CatalogueItem.find_by!(account: shop, sku: '090').kind).to eq('service')
  end

  it 'invalidates a stale preview after changes to a mapped field' do
    preview = importer.preview(csv, mapping: columns)
    weight.update!(definition: weight.definition.merge('unit' => 'g'))
    expect { importer.confirm(preview[:preview_id]) }.to raise_error(Plugent::RequestError)
    expect(Plugent::CatalogueItem.where(account: shop)).to be_empty
  end

  it 'rejects missing decisions, formulas and duplicate option tuples' do
    expect { importer.preview(csv, mapping: columns.except('skip_8')) }.to raise_error(Plugent::RequestError)
    bad = csv.sub('Gloss', 'Matte').sub('Setup', '=1+2')
    expect(importer.preview(bad, mapping: columns)[:valid_count]).to eq(0)
  end

  it 'supersedes a pending preview when the owner remaps the same file' do
    first = importer.preview(csv, mapping: columns)
    changed = columns.except(weight.storage_key).merge('skip_5' => 'ওজন')
    second = importer.preview(csv, mapping: changed)
    expect { importer.confirm(first[:preview_id]) }.to raise_error(Plugent::RequestError)
    result = importer.confirm(second[:preview_id])
    expect(result['created_count']).to eq(3)
    expect(Plugent::CatalogueItem.find_by!(account: shop, sku: '005').owner_fields).to eq({})
  end

  it 'reports an existing SKU on every row in a conflicting group' do
    Plugent::CatalogueItem.create!(account: shop, name: 'Other', sku: '005', kind: 'product', price_mode: 'quote')
    notes = importer.preview(csv, mapping: columns)[:notes]
    expect(notes.select { |note| note['code'] == 'duplicate_sku' }.pluck('row')).to eq([2, 3])
  end

  it 'shows all reviewed values even for exact template uploads' do
    result = importer.preview("name,sku,price_mode,price_bdt,stock,image_reference\nInk,017,fixed,12,1,\n")
    expect(result[:accepted].first.fetch('values')).to include('price_bdt' => '12', 'stock' => 1)
  end

  it 'rejects a review payload inconsistent with the staged write' do
    id = importer.preview(csv, mapping: columns)[:preview_id]
    entry = Plugent::ImportPreview.find(id)
    entry.accepted.first['values']['price_bdt'] = '5'
    entry.save!
    expect { importer.pending(id) }.to raise_error(Plugent::RequestError)
    expect { importer.confirm(id) }.to raise_error(Plugent::RequestError)
  end

  it 'allows only the latest pending review even when the file changes' do
    id = importer.preview(csv, mapping: columns)[:preview_id]
    latest = importer.preview(csv.gsub('hidden-cost', 'changed'), mapping: columns)[:preview_id]
    expect { importer.confirm(id) }.to raise_error(Plugent::RequestError)
    expect(Plugent::ImportPreview.find(id).rows).to be_empty
    expect(importer.confirm(latest)['created_count']).to eq(2)
  end

  it 'distinguishes identical groups from conflicting changes without updating either' do
    importer.confirm(importer.preview(csv, mapping: columns)[:preview_id])
    repeated = importer.preview(csv, mapping: columns)
    changed = importer.preview(csv.gsub('১২০', '১২১'), mapping: columns)
    expect(repeated[:notes].select { |row| row['code'] == 'unchanged' }.pluck('row')).to eq([2, 3, 4])
    expect(changed[:notes].select { |row| row['code'] == 'duplicate_sku' }.pluck('row')).to eq([2, 3])
    expect(changed[:valid_count]).to eq(0)
    expect(Plugent::CatalogueItem.find_by!(account: shop, sku: '005').price_bdt).to eq(120)
  end

  it 'withholds incompatible suggestions even for known names' do
    weight
    data = importer.inspect_headers("ওজন,stock,price_bdt,name\n3 ft,1.5,free,Drill\n")
    expect(data[:suggestions]).to eq('name' => 'name')
  end
end
