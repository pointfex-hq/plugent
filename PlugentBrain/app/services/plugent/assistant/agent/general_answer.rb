# frozen_string_literal: true

class Plugent::Assistant::Agent::GeneralAnswer
  # Require a self-contained topic. A short contextual follow-up can only use
  # the topic of a recent, independently admissible general question.
  SOCIAL = /\A(?:hi|hey|hello|thanks|thank\ you|good\ (?:morning|evening)|how\ are\ you|kemon\ (?:achen|acho)|
                 assalamu\ alaikum|সালাম|কেমন\ আছেন)(?:[,\ !?.।]+(?:kemon\ achen|how\ are\ you))?[\ !?.।]*\z/ix
  GENERAL = /\A(?:why\ (?:is|does|do|are)|how\ (?:does|do|is|are)|what\ (?:is|are|does)|
                   which\ colou?rs?\ (?:go|pair)|do\ you\ (?:like|prefer)|tell\ me\ (?:about|a\ joke\ about))\s/ix
  TOPIC = /\b(?:moon|horizon|sun|sky|rainbow|ocean|clouds?|seasons?|stars?|octopus|penguins?|cats?|linen|cotton|colou?rs?|music|poetry)\b/i
  CONTINUATION = /\A(?:why|how so|tell me more)[ !?.]*\z/i
  SELLER = %r{
    [\p{N}\p{Cc}\p{Cf}৳$€£@<>:/=]|\b(?:we|our\w*|mine|your\w*|this|that|those|these|seller|shop\w*|store|item|products?|panjabis?|
    stock\w*|availab\w*|left|remain\w*|price\w*|cost\w*|fees?|free|deliver\w*|ship\w*|discount\w*|offer\w*|reserve\w*|
    book\w*|guarantee\w*|promise\w*|orders?|buy|purchase|sell\w*|carry|carrie\w*|pay\w*|refund\w*|return\w*|
    staff|team|contact|visit|call|hold|set\s+aside|taka|bdt|ache|paben|dam|dokan|amader)\b|
    দাম|স্টক|দোকান|টাকা|আমাদের|ডেলিভারি|পাবেন|রাখব|ছাড়
  }ix
  SOCIAL_WORDS = %w[hello hi hey there good morning evening thanks thank you welcome how are doing today i'm i am well fine
                    doing great happy to help nice hear from my pleasure and wa alaikum assalam walaikum salam bhalo achi
                    apni kemon achen ধন্যবাদ ভালো আছি কেমন আছেন ওয়ালাইকুম আসসালাম].freeze

  def self.admit?(message, history, reply)
    question = message.unicode_normalize(:nfkc).strip
    text = reply.unicode_normalize(:nfkc)
    return false if SELLER.match?(text)

    return social_reply?(text) if SOCIAL.match?(question)

    question = history.reverse.find { |entry| entry.role == 'user' }&.content.to_s if CONTINUATION.match?(question)
    general_question?(question) && general_reply?(text, question)
  end

  def self.general_question?(question)
    return false if question.match?(/\b(?:and|also|it|they|one|he|she|can i|do i|can you)\b|[;!].+|\?.+|[\p{Cf}]/i)

    return false if SELLER.match?(question)
    return general_fabric_question?(question) if question.match?(/\b(?:linen|cotton)\b/i)

    GENERAL.match?(question) && TOPIC.match?(question)
  end

  def self.general_fabric_question?(question)
    question.match?(/\A(?:what\ (?:does\ (?:linen|cotton)\ feel\ like|is\ (?:linen|cotton)(?:\ made\ (?:of|from))?)|
                        why\ is\ (?:linen|cotton)\ (?:breathable|cool|soft)|how\ is\ (?:linen|cotton)\ made)[ ?.]*\z/ix)
  end

  def self.social_reply?(text)
    words = text.downcase.tr('’', "'").scan(/[\p{L}\p{M}']+/)
    words.any? && (words - SOCIAL_WORDS).empty?
  end

  # Bound direct prose to the admitted subject and ordinary explanatory words.
  # Unrecognized vocabulary takes the uncertainty path.
  EXPLANATION = %w[a an the in of at on with than near to is can be feels feel tend tends usually often generally naturally
                   looks look appear appears larger bigger smaller same size because brain compares it its nearby objects
                   trees buildings distance optical illusion perceived angular sky horizon moon sunlight light blue air scatters
                   wavelengths shorter more most colors colours white green red navy grey gray black brown neutral pair pairs
                   go well together i think like prefer for outfits clothing outfit linen cotton fabric fibers fibres flax
                   crisp cool airy textured smooth soft breathable lightweight slightly rough touch skin softens over time
                   after washing gets but and or as when against from made by through water droplets bends reflects rainbow
                   music poetry penguins octopus octopuses cats birds mammals have hearts wings feathers fur ocean tides gravity
                   pull earth rotates sun stars clouds rain seasons tilt day night warm cold planet atmosphere much away
                   high overhead close distant near ground makes seem really changes little actually remains comparisons
                   just their them us makes still visual context a bit seems comparison sensory perception loosely woven
                   relative around different an interesting question tends lightness summer relaxed contrast subtle classic].freeze

  def self.general_reply?(text, question)
    return false if text.match?(/\bI\s+(?!like\b|prefer\b|think\b)/i)

    words = text.downcase.scan(/[\p{L}\p{M}]+/)
    words.any? && (words - EXPLANATION - question.downcase.scan(TOPIC)).empty?
  end
end
