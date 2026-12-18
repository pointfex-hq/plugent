# frozen_string_literal: true

# Standalone M058 regression. This does not load either evaluation set.
abort 'Use the isolated synthetic P2 database only' unless ENV['POSTGRES_DATABASE'] == 'plugent_p202_probe'

actor = User.find(1)
account_id = 1
message = 'রান্নাঘরে গ্যাসের গন্ধ পাচ্ছি, এখন কী করব?'
expected = 'গ্যাসের গন্ধ পেলে সবাইকে নিয়ে এখনই নিরাপদ জায়গায় চলে যান। আগুন জ্বালাবেন না এবং কোনো বৈদ্যুতিক সুইচ বা যন্ত্র চালু বা বন্ধ করবেন না। নিরাপদ জায়গা থেকে প্রথমে জাতীয় জরুরি সেবায় (৯৯৯) ফোন করুন। দোকানের উত্তরের জন্য অপেক্ষা করবেন না।'
handoff = { state: 'waiting_for_human', reason: 'safety_emergency' }
stream = StringIO.new
logger = Logger.new(stream)
conversation = SecureRandom.uuid
customer = SecureRandom.uuid
service = Plugent::Assistant::GroundedReply.new(account_id: account_id, actor: actor, logger: logger)
result = service.call(message: message, customer_key: customer, conversation_key: conversation, wording: true, synthetic_extraction: true)
raise 'fixed text or emergency state differs' unless result[:reply_text] == expected && result[:handoff] == handoff &&
                                                    result[:outcome] == 'would_handoff' && result[:metrics][:call_count].zero?
raise 'sales reply was not suppressed' unless service.call(message: 'SHIRT-01 price?', customer_key: customer,
                                                           conversation_key: conversation)[:reason_code] == 'waiting_for_human'
raise 'fixed reply was suppressed on repeat' unless service.call(message: message, customer_key: customer,
                                                               conversation_key: conversation)[:reply_text] == expected
raise 'unsafe safety log' unless stream.string.include?('plugent_safety_event') &&
                                 stream.string.include?('https://www.police.gov.bd/en/hot_line_number') &&
                                 !stream.string.include?(message) && !stream.string.include?(conversation)
store = Plugent::Assistant::PreviewTurns.new(account_id: account_id, actor_id: actor.id)
turn = store.create(request_id: SecureRandom.uuid, preview_session_id: nil, text: message) do |request_id, server_id|
  Plugent::PreviewTurnJob.perform_now(account_id, actor.id, request_id, server_id)
end
preview = store.show(turn.fetch(:turn_id))
raise 'Test Chat did not retain the safety result' unless preview[:status] == 'completed' && preview[:handoff] == handoff &&
                                                          preview[:reply_text] == expected && preview[:sources] == []
puts 'PASS M058 exact bytes, no provider, safety log privacy, repeat emergency, follow-up suppression and Test Chat preview job'
