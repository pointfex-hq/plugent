# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Opt-in live Groq agent smoke test (P2.1-08)', type: :model do
  self.use_transactional_tests = false

  it 'runs a real Groq tool-calling turn against fictional data when explicitly opted in' do
    unless ENV['PLUGENT_RUN_LIVE_GROQ_SMOKE'] == 'true' && ENV['GROQ_API_KEY'].present?
      skip 'Opt-in live smoke test skipped by default (set PLUGENT_RUN_LIVE_GROQ_SMOKE=true and GROQ_API_KEY to run).'
    end

    account = create(:account, name: 'Live Smoke Synthetic Shop')
    owner = create(:user, account: account, role: :administrator)
    Plugent::ShopContext.with(account_id: account.id, actor: owner, write: true) do
      Plugent::CatalogueItem.create!(
        account_id: account.id, kind: 'product', name: 'Synthetic Cotton Panjabi', sku: 'SMK-PNJ-01',
        category: 'Panjabi', description: 'Synthetic 100% Cotton Panjabi.',
        custom_fields: { 'material' => '100% Cotton' }, price_mode: 'fixed', price_bdt: 1750, stock: 5, status: 'visible'
      )
      Plugent::BusinessSetting.create!(account_id: account.id, language: 'en', tone: 'friendly', delivery_fee_bdt: 60)
    end

    context = Plugent::AssistantContext.for_owner_preview(account_id: account.id, actor: owner)
    runtime = Plugent::Assistant::AgentRuntime.new
    result = runtime.call(context: context, session_key: "preview:#{SecureRandom.uuid}",
                          message: 'What is the price and material of SMK-PNJ-01?')

    expect(result[:outcome]).to eq('answer')
    expect(result[:reply_text]).to be_present
    expect(result.dig(:trace, :tool_calls)).to be >= 1
  ensure
    if defined?(account) && account&.persisted?
      Plugent::ShopContext.with(account_id: account.id, actor: owner, write: true) do
        Plugent::CatalogueItem.where(account_id: account.id).delete_all
        Plugent::BusinessSetting.where(account_id: account.id).delete_all
      end
      owner.account_users.delete_all
      owner.destroy!
      account.destroy!
    end
  end
end
