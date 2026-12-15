# frozen_string_literal: true

require_relative 'fixtures'
require_relative '../../phase-2-acceptance/preflight_probe'
require 'csv'

destination = ENV.fetch('PRIVATE_FIXTURE_DIR')
abort unless destination.start_with?('/tmp/') && !File.exist?(destination)
Dir.mkdir(destination, 0o700)

def save_private(dir, name, value)
  File.open(File.join(dir, name), 'wx', 0o600) { |f| f.write(value) }
end

def login(role, amount)
  password = "Local9!#{SecureRandom.hex(15)}"
  user = User.create!(name: 'Fictional tester', email: "user-#{SecureRandom.hex(8)}@example.invalid",
                      password: password, confirmed_at: Time.current)
  AccountUser.create!(account: @acc, user: user, role: role)
  { email: user.email, password: password, accountId: @id, sku: @simple.sku, expectedPrice: amount.to_s }
end

shops = []
owners = {}
staff = []
[1750, 2400].each do |amount|
  seed
  @acc.update!(name: "Fictional rehearsal #{amount}")
  shops << { account_id: @id, owner_id: @own.id }
  Plugent::ShopContext.with(account_id: @id, actor: @own, write: true) do
    Plugent::SetupProfile.create!(account: @acc, template_key: 'other', step: 2)
    @simple.update!(price_bdt: amount)
    Plugent::CatalogueItem.create!(account_id: @id, kind: 'product', status: 'hidden',
                                   name: 'Private sample', sku: 'SMK-1750X', price_mode: 'fixed', price_bdt: 999, stock: 1)
    48.times do |n|
      Plugent::CatalogueVariant.create!(account_id: @id, catalogue_item: @item, options: { 'size' => "S#{n}" },
                                        price_bdt: 1450, stock: 2)
    end
    [true, false].each do |private_note|
      Plugent::KnowledgeEntry.create!(account_id: @id, kind: 'faq', title: "Sample #{private_note}",
                                      body: private_note ? 'PRIVATE_REHEARSAL' : 'Open on Saturday', active: true, private_entry: private_note)
    end
    raise unless Plugent::CatalogueVariant.where(account_id: @id).count == 50
  end
  25.times { owners["login#{owners.length}"] = login(:administrator, amount) }
  staff << login(:agent, amount)
  save_private(destination, "mapped-#{@id}.csv", CSV.generate { |csv|
    csv << %w[Code Product Mode Amount Quantity]
    csv << ["CSV-#{amount}", 'Fictional mapped item', 'fixed', amount, 2]
  })
end
manifest = { shops: shops, sha256: fixture_digest(shops.map(&:values)) }
shops.each { |pair| check_isolation(*pair.values) }
save_private(destination, 'fixtures.json', JSON.generate(manifest))
save_private(destination, 'owners.json', JSON.generate(owners))
save_private(destination, 'staff.json', JSON.generate(staff))
puts({ shops: shops.size, owners: owners.size, staff: staff.size, variants_per_shop: 50, isolated: true,
       sha256: manifest[:sha256] }.to_json)
