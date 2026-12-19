# frozen_string_literal: true

# Rails runner stdin receives only validated numeric account/owner pairs.
def fixture_digest(shops)
  rows = shops.sort.map do |account, owner|
    Plugent::ShopContext.with(account_id: account, actor: User.find(owner), owner: true) do
      [account, owner, *[Plugent::CatalogueItem, Plugent::CatalogueVariant,
                         Plugent::ShopField, Plugent::ItemFieldValue, Plugent::VariantIdentity, Plugent::BusinessSetting, Plugent::KnowledgeEntry].map do |model|
        model.where(account_id: account).order(:id).map { |r| r.attributes.sort.to_h }
      end]
    end
  end
  Digest::SHA256.hexdigest(rows.to_json)
end

def check_isolation(account, owner)
  Plugent::ShopContext.with(account_id: account, actor: User.find(owner), write: true) do
    Plugent::KnowledgeEntry.where(account_id: account).limit(1).pluck(:topic_id, :variant_id, :starts_at)
    Plugent::BusinessSetting.where(account_id: account).limit(1).pluck(:delivery_mode, :fulfillment_method, :shop_timezone)
    gap = Plugent::KnowledgeGap.find_or_create_by!(account_id: account, topic: 'warranty')
    gap.update!(dismissed_at: Time.current)
    raise unless Plugent::KnowledgeGap.exists?(gap.id)

    Account.connection.execute("SELECT set_config('plugent.actor_id', '', true)")
    raise if Plugent::KnowledgeGap.exists?(gap.id)

    raise ActiveRecord::Rollback
  end
  true
end

if defined?(shops)
  control = Plugent::Assistant::LlmControlStore.new.current
  profile = Plugent::Assistant::LlmProfileRegistry.new.fetch(control.active_profile_key)
  raise unless profile && profile.fingerprint == control.active_profile_fingerprint && profile.credential_alias.present?
  raise if control.paused? || control.draining?

  profile.validate_eligibility!
  result = { runtime_role: Account.connection.select_value('SELECT current_user'),
             database: Account.connection.current_database, fixtures: fixture_digest(shops),
             profile: profile.fingerprint, disabled: ENV['PLUGENT_PHOTO_MATCHING_DISABLED'] == 'true' && ENV['PLUGENT_PHOTO_ENCODER_URL'].blank?,
             isolated: check_isolation(*shops.first) }
  puts "PREFLIGHT=#{result.to_json}"
end
