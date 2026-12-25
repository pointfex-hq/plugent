# frozen_string_literal: true

# Fictional evaluation shops. Criteria are deliberately loaded only by the reviewer.
module Pass5Fixtures
  def bd_fixtures
    data = JSON.parse(File.read(File.join(__dir__, 'bd.json')))
    shops = data.fetch('shops').to_h do |label, shop|
      account = create(:account, name: label)
      owner = create(:user, account: account, role: :administrator)
      items = Plugent::ShopContext.with(account_id: account.id, actor: owner, write: true) do
        inside, outside = shop.fetch('fees')
        Plugent::BusinessSetting.create!(account_id: account.id, language: 'bn', tone: shop.fetch('tone'),
                                         delivery_fee_inside_dhaka_bdt: inside, delivery_fee_outside_dhaka_bdt: outside)
        Plugent::KnowledgeEntry.create!(account_id: account.id, kind: 'policy', title: 'Shop policy',
                                        body: shop.fetch('policy'), active: true, private_entry: false)
        shop.fetch('products').each_with_index.map do |(name, price, stock, description, options), i|
          item = Plugent::CatalogueItem.create!(account_id: account.id, name: name, sku: "BD-#{i + 1}", kind: 'product',
                                               price_mode: 'fixed', price_bdt: price, stock: stock, status: 'visible',
                                               description: description, custom_fields: { 'supplier_cost' => 'PrivateProbe' })
          Array(options).each do |color, size, amount, available|
            Plugent::CatalogueVariant.create!(account_id: account.id, catalogue_item: item, options: { 'color' => color, 'size' => size },
                                               option_signature: [color, size].join('-'), price_bdt: amount, stock: available)
          end
          item
        end
      end
      publish_fixture(account, owner)
      [label, [account, owner, items]]
    end
    data.fetch('cases').map do |row|
      [row, *shops.fetch(row.fetch('shop'))]
    end
  end

  def bd_sessions(fixtures)
    memory = Plugent::Assistant::ConversationMemory.new
    fixtures.map do |row, account, owner, items|
      context = Plugent::AssistantContext.for_owner_preview(account_id: account.id, actor: owner)
      key = SecureRandom.hex(32)
      if row['history']
        name, buyer, reply = row['history']
        item = items.find { |entry| entry.name == name }
        state = { selected_item: { id: item.id, name: item.name, sku: item.sku } }
        saved = memory.commit_proposal(account_id: account.id, session_key: key,
                                       proposal: { state: state, user_message: buyer, assistant_message: reply })
        raise 'seed unavailable' unless saved[:committed]
      end
      [row.fetch('id'), context, key, row.fetch('question')]
    end
  end
end
