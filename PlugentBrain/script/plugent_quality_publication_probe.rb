# frozen_string_literal: true

abort 'Use the isolated answer-quality database' unless ENV['POSTGRES_DATABASE'] == 'plugent_quality_stage'

owner, other, staff = User.find(1, 2, 3)
session = ActionDispatch::Integration::Session.new(Rails.application)
path = '/api/v1/accounts/1/plugent/knowledge'
headers = owner.create_new_auth_token
check = lambda do |label, result|
  raise label unless result

  puts "PASS #{label}"
end
nonce = SecureRandom.hex(6)
title = "Publication #{nonce}"
base = { kind: 'policy', title: title, body: 'Published fictional policy.' }
create = lambda do |attributes, credentials = headers|
  session.post(path, params: base.merge(attributes), headers: credentials, as: :json)
  JSON.parse(session.response.body)
end

create.call({ active: true }, staff.create_new_auth_token)
check.call('Staff cannot publish', session.response.status == 403)
create.call({ active: true }, other.create_new_auth_token)
check.call('A foreign Owner cannot publish', session.response.status == 404)

draft = create.call(active: false).fetch('data')
check.call('Owner may save a draft', session.response.status == 201 && !draft.fetch('active'))
retrieval = Plugent::Assistant::Retrieval.new(account_id: 1, actor: owner)
lookup = ->(item = nil) { retrieval.call(query: title, item_id: item)[:knowledge] }
check.call('Draft is excluded', lookup.call.empty?)
session.patch("#{path}/#{draft.fetch('id')}", params: { active: true, revision: draft.fetch('revision') }, headers: headers, as: :json)
check.call('Owner publishes with a new source revision',
           session.response.status == 200 && lookup.call.sole.fetch('revision') == draft.fetch('revision') + 1)
create.call(active: true, private_entry: true)
create.call(active: true, expires_at: 1.day.ago.iso8601)
create.call(active: true, timed_offer: true)
check.call('Timed offer requires an expiry', session.response.status == 422)
check.call('Private and expired rows are excluded', lookup.call.pluck('id') == [draft.fetch('id')])

foreign = Plugent::ShopContext.with(account_id: 2, actor: other, owner: true, write: true) do
  Plugent::KnowledgeEntry.create!(account_id: 2, **base)
  Plugent::CatalogueItem.create!(account_id: 2, name: "Foreign #{nonce}", category: 'shirts', kind: 'product',
                                 status: 'visible', price_mode: 'fixed', price_bdt: 100)
end
create.call(active: true, catalogue_item_id: foreign.id)
check.call('Foreign product scope is rejected', session.response.status == 422 && lookup.call.size == 1)
item = Plugent::ShopContext.with(account_id: 1, actor: owner, owner: true, write: true) do
  Plugent::CatalogueItem.create!(account_id: 1, name: "Local #{nonce}", category: 'Shirts', kind: 'product',
                                 status: 'visible', price_mode: 'fixed', price_bdt: 100)
end
category = create.call(active: true, category: 'shirts').fetch('data')
check.call('Category scope takes priority only for a matching product', lookup.call(item.id).sole.fetch('id') == category.fetch('id') &&
                                                                      lookup.call.sole.fetch('id') == draft.fetch('id'))
exception = create.call(active: true, catalogue_item_id: item.id).fetch('data')
check.call('Product exception takes priority within the shop', lookup.call(item.id).sole.fetch('id') == exception.fetch('id'))
legacy = Plugent::ShopContext.with(account_id: 1, actor: owner, owner: true, write: true) do
  Plugent::KnowledgeEntry.create!(account_id: 1, kind: 'faq', title: "Legacy #{nonce}", body: 'Legacy fictional answer.')
end
check.call('Legacy active knowledge remains available', retrieval.call(query: legacy.title)[:knowledge].sole.fetch('id') == legacy.id)
