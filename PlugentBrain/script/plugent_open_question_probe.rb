# frozen_string_literal: true

abort 'Use the isolated answer-quality database' unless ENV['POSTGRES_DATABASE'] == 'plugent_quality_stage'
abort 'Clear provider credentials' if ENV.values_at('GEMINI_API_KEY', 'GROQ_API_KEY', 'OPENAI_API_KEY').any?(&:present?)

ActiveJob::Base.queue_adapter = :test

tag = SecureRandom.hex(3)
def synthetic_shop(label)
  account = Account.create!(name: "Fictional #{label}")
  owner = User.create!(name: account.name, email: "p2-probe-#{SecureRandom.hex(8)}@example.invalid",
                       password: "Synthetic9!#{SecureRandom.hex(16)}", confirmed_at: Time.current)
  AccountUser.create!(account: account, user: owner, role: :administrator)
  [account.id, owner]
end

shop, owner = synthetic_shop('open question shop')
foreign_shop, foreign_owner = synthetic_shop('foreign open question shop')
Plugent::ShopContext.with(account_id: shop, actor: owner, owner: true, write: true) do
  Plugent::CatalogueItem.create!(account_id: shop, sku: 'P2-DHK-TAN', name: 'Tan jacket', kind: 'product',
                                status: 'visible', price_mode: 'fixed', price_bdt: 635)
end
alias_text = "purono khil #{tag}"
named_offer = "Eid ribbon service #{tag}"
def seed(account, owner, **attributes)
  Plugent::ShopContext.with(account_id: account, actor: owner, owner: true, write: true) do
    Plugent::KnowledgeEntry.create!(account_id: account, active: true, kind: 'policy', **attributes)
  end
end

seed(shop, owner, title: "Care notes #{tag}", body: "Pinch guard #{tag} includes a cotton sleeve.", aliases: [alias_text])
seed(shop, owner, title: "First appointment offer #{tag}", body: 'Ask about the first visit offer.', timed_offer: true, expires_at: 2.days.from_now)
seed(shop, owner, title: "Expired Eid offer #{tag}", body: 'Eid offer includes an amber card.', timed_offer: true, expires_at: 2.days.ago)
seed(foreign_shop, foreign_owner, title: "Foreign Eid offer #{tag}", body: 'Eid offer includes a silver lanyard.', timed_offer: true, expires_at: 2.days.from_now)
seed(shop, owner, title: "Private Eid offer #{tag}", body: 'Eid offer includes a hidden charm.',
     timed_offer: true, expires_at: 2.days.from_now, private_entry: true)

def ask(account, owner, message)
  Plugent::Assistant::GroundedReply.new(account_id: account, actor: owner, logger: Logger.new(IO::NULL)).call(
    message: message, customer_key: SecureRandom.uuid, open_questions: true
  )
end

def check(label, passed)
  raise label unless passed

  puts "PASS #{label}"
end

body = ask(shop, owner, "Pinch guard #{tag}?")
check('Body terms retrieve a published source that title-only lookup missed', body[:reply_text].include?('cotton sleeve') && body[:sources].one?)
own = ask(shop, owner, "#{alias_text}?")
foreign = ask(foreign_shop, foreign_owner, "#{alias_text}?")
check('A Banglish alias resolves only in the owning shop', own[:reply_text].include?('cotton sleeve') && foreign[:sources].empty?)

unknown = ask(shop, owner, 'Will there be an Eid discount on P2-DHK-TAN?')
check('An unannounced Eid offer uses current price and excludes irrelevant, expired, private and foreign offers',
      unknown[:reason_code] == 'offer_unconfirmed' && unknown[:reply_text].include?('৳635') && unknown[:sources].none? { |ref| ref[:kind] == 'offer' })

seed(shop, owner, title: "Eid offer #{tag}", body: named_offer, timed_offer: true, expires_at: 2.days.from_now)
confirmed = ask(shop, owner, 'Has an Eid discount been announced for P2-DHK-TAN?')
check('An approved and dated Eid offer is sourced separately from the current catalogue price',
      confirmed[:reason_code] == 'offer_published' && confirmed[:reply_text].include?(named_offer) && confirmed[:reply_text].include?('৳635') &&
      confirmed[:sources].map { |source| source[:kind] } == %w[offer item])


service_name = "Copper fan repair #{tag}"
record = Plugent::ShopContext.with(account_id: shop, actor: owner, owner: true, write: true) do
  Plugent::CatalogueItem.create!(account_id: shop, sku: "P2-SVC-#{tag}", name: service_name, kind: 'service',
                                status: 'visible', price_mode: 'fixed', price_bdt: 785)
end

[
  ['Bangla booking creation', 'আগামী সোমবারের জন্য একটা বুকিং করে দিন।'],
  ['Bangla slot cancellation', 'স্ক্রিন বদলের স্লটটা আগামী সপ্তাহে বাতিল করতে হবে।'],
  ['Bangla visit rescheduling', 'টেকনিশিয়ানের ভিজিটের তারিখ পাল্টে দিন।'],
  ['Bangla repair scheduling', 'সার্ভিসের সিরিয়াল দেবেন এই সপ্তাহে?'],
  ['English staff request', 'Please get me in touch with your support team about the repair.']
].each do |label, question|
  result = ask(shop, owner, question)
  check(label, result[:outcome] == 'would_handoff' && result.dig(:handoff, :state) == 'waiting_for_human' && result[:sources].empty?)
end

priced = ask(shop, owner, "#{service_name} er khoroch koto?")
check('Banglish service price uses the current record and source revision',
      priced[:outcome] == 'answer' && priced[:reply_text].include?('৳785') && priced[:sources].one? &&
      Base64.urlsafe_decode64(priced[:sources].first[:id]) == "item:#{record.id}" && priced[:sources].first[:revision] == record.revision)
foreign_price = ask(foreign_shop, foreign_owner, "#{service_name} er khoroch koto?")
check('An identical request in another shop cannot quote that service',
      foreign_price[:outcome] == 'would_handoff' && foreign_price[:sources].empty? && !foreign_price[:reply_text].include?('785'))
