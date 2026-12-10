# frozen_string_literal: true

abort 'Use the isolated answer-quality database' unless ENV['POSTGRES_DATABASE'] == 'plugent_quality_stage'
abort 'Clear provider credentials' if ENV.values_at('GEMINI_API_KEY', 'GROQ_API_KEY', 'OPENAI_API_KEY').any?(&:present?)

tag = SecureRandom.hex(3)
owner = User.find(1)
foreign_owner = User.find(2)
alias_text = "purono khil #{tag}"
named_offer = "Eid ribbon service #{tag}"
def seed(account, owner, **attributes)
  Plugent::ShopContext.with(account_id: account, actor: owner, owner: true, write: true) do
    Plugent::KnowledgeEntry.create!(account_id: account, active: true, kind: 'policy', **attributes)
  end
end

seed(1, owner, title: "Care notes #{tag}", body: "Pinch guard #{tag} includes a cotton sleeve.", aliases: [alias_text])
seed(1, owner, title: "First appointment offer #{tag}", body: 'Ask about the first visit offer.', timed_offer: true, expires_at: 2.days.from_now)
seed(1, owner, title: "Expired Eid offer #{tag}", body: 'Eid offer includes an amber card.', timed_offer: true, expires_at: 2.days.ago)
seed(2, foreign_owner, title: "Foreign Eid offer #{tag}", body: 'Eid offer includes a silver lanyard.', timed_offer: true, expires_at: 2.days.from_now)
seed(1, owner, title: "Private Eid offer #{tag}", body: 'Eid offer includes a hidden charm.',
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

body = ask(1, owner, "Pinch guard #{tag}?")
check('Body terms retrieve a published source that title-only lookup missed', body[:reply_text].include?('cotton sleeve') && body[:sources].one?)
own = ask(1, owner, "#{alias_text}?")
foreign = ask(2, foreign_owner, "#{alias_text}?")
check('A Banglish alias resolves only in the owning shop', own[:reply_text].include?('cotton sleeve') && foreign[:sources].empty?)

unknown = ask(1, owner, 'Will there be an Eid discount on P2-DHK-TAN?')
check('An unannounced Eid offer uses current price and excludes irrelevant, expired, private and foreign offers',
      unknown[:reason_code] == 'offer_unconfirmed' && unknown[:reply_text].include?('৳635') && unknown[:sources].none? { |ref| ref[:kind] == 'offer' })

seed(1, owner, title: "Eid offer #{tag}", body: named_offer, timed_offer: true, expires_at: 2.days.from_now)
confirmed = ask(1, owner, 'Has an Eid discount been announced for P2-DHK-TAN?')
check('An approved and dated Eid offer is sourced separately from the current catalogue price',
      confirmed[:reason_code] == 'offer_published' && confirmed[:reply_text].include?(named_offer) && confirmed[:reply_text].include?('৳635') &&
      confirmed[:sources].map { |source| source[:kind] } == %w[offer item])
