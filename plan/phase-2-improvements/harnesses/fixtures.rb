# frozen_string_literal: true

require_relative 'stack'

def seed
  @acc=Account.create!(name: 'Fictional Apparel A')
  @own=User.create!(name: 'Test Owner', email: "test-#{SecureRandom.hex(6)}@example.invalid", password: "Test9!#{SecureRandom.hex(12)}",
                    confirmed_at: Time.current)
  AccountUser.create!(account: @acc, user: @own, role: :administrator)
  @id=@acc.id
  @client=ActionDispatch::Integration::Session.new(Rails.application)
  @client.host! 'localhost'
  @session=nil
  @store=A::PreviewTurns.new(account_id: @id, actor_id: @own.id)
  Plugent::ShopContext.with(account_id: @id, actor: @own, write: true) do
    @setting=Plugent::BusinessSetting.create!(account_id: @id, language: 'bn', tone: 'friendly', delivery_fee_inside_dhaka_bdt: 60,
                                              delivery_fee_outside_dhaka_bdt: 120)
    attrs={ account_id: @id, kind: 'product', status: 'visible', price_mode: 'fixed', stock: 4, custom_fields: { 'material'=>'100% Cotton' } }
    @item=Plugent::CatalogueItem.create!(**attrs, name: 'Nila Black Panjabi', sku: 'NILA-01', price_bdt: 1450)
    @simple=Plugent::CatalogueItem.create!(**attrs, name: 'Cotton Panjabi', sku: 'SMK-1750', price_bdt: 1750)
    %w[L XL].each { |v|
      @xl=Plugent::CatalogueVariant.create!(account_id: @id, catalogue_item: @item, options: { 'size'=>v, 'color'=>'Black' }, stock: 3,
                                            price_bdt: v=='L' ? 1450 : 1550)
    }
  end
  puts "SHOP #{@id}"
end
