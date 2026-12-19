# frozen_string_literal: true

class Plugent::Assistant::TailoredReply
  SLOT = /\{\{(F[1-5])\}\}/
  COMPARISON = /compar|versus|difference|cheaper|budget|তুলনা|পার্থক্য|কম দাম|kom dam/i
  REPAIR = /repair|fix|estimate|মেরামত|thik korte/i
  OFFER = /offer|discount|eid|অফার|ছাড়|ছাড়|ঈদ/i
  DELIVERY = /deliver|shipping|courier|ডেলিভারি|ডেলিভারী/i
  OCCASION = /\b(?:party|wedding|occasion)\b|অনুষ্ঠান|বিয়ে|biye/i
  SENSITIVE = /@|[0-9০-৯]{7,}|password|credential|private\s+notes?|(?:home|personal)\s+address|ব্যক্তিগত/i

  # These transitions carry no shop facts. Facts and policy conditions enter the reply only through slots.
  FRAMES = {
    'en' => ['For your comparison,', 'To compare the options,', 'For your budget,', 'On availability,', 'For delivery,',
             'For the details,', 'For your question,', 'Here is what I can confirm:', 'Also,'],
    'bn' => ['তুলনার জন্য,', 'বাজেটের কথা ভাবলে,', 'স্টক সম্পর্কে,', 'ডেলিভারির জন্য,', 'নীতির বিষয়ে,',
             'যা নিশ্চিত করতে পারছি:', 'আরও একটি তথ্য:'],
    'banglish' => ['Compare korar jonno,', 'Budget-er jonno,', 'Stock-er byapare,', 'Delivery-er jonno,', 'Policy-er byapare,',
                   'Ja confirm korte parchi:', 'Aro ekta kotha:'],
    'mixed' => ['তুলনা করার জন্য,', 'Budget-এর জন্য,', 'Stock-এর বিষয়ে,', 'Delivery-এর জন্য,', 'Policy-এর বিষয়ে,',
                'যা confirm করতে পারছি:', 'আরও একটি তথ্য:']
  }.freeze
  ADVICE = {
    comparison: {
      'en' => ['When comparing options, consider which features you will actually use.',
               'If budget matters most, compare the total including delivery.'],
      'bn' => ['বিকল্প তুলনা করার সময় কোন বৈশিষ্ট্যগুলো ব্যবহার করবেন, তা ভাবতে পারেন।', 'বাজেট গুরুত্বপূর্ণ হলে ডেলিভারিসহ মোট খরচ তুলনা করুন।'],
      'banglish' => ['Option compare korar shomoy kon features use korben, sheta bhabun.',
                     'Budget important hole delivery-shoho total compare korun.'],
      'mixed' => ['Option তুলনা করার সময় কোন features ব্যবহার করবেন, তা ভাবতে পারেন।', 'Budget গুরুত্বপূর্ণ হলে delivery-সহ মোট খরচ তুলনা করুন।']
    },
    repair: {
      'en' => ['For a repair estimate, ask what the inspection and parts would cost separately.'],
      'bn' => ['মেরামতের আনুমানিক খরচ জানতে পরীক্ষা ও যন্ত্রাংশের দাম আলাদা করে জানতে পারেন।'],
      'banglish' => ['Repair estimate-er jonno inspection ar parts-er dam alada kore jiggesh korun.'],
      'mixed' => ['Repair estimate-এর জন্য inspection আর parts-এর খরচ আলাদা করে জানতে পারেন।']
    },
    offer: {
      'en' => ['Before relying on an offer, confirm its dates and eligibility.'],
      'bn' => ['অফারের ওপর নির্ভর করার আগে তারিখ ও যোগ্যতার শর্ত জেনে নিন।'],
      'banglish' => ['Offer use korar age tarikh ar eligibility confirm korun.'],
      'mixed' => ['Offer ব্যবহার করার আগে তারিখ আর eligibility confirm করুন।']
    },
    delivery: {
      'en' => ['When comparing costs, include delivery in your total.'],
      'bn' => ['খরচ তুলনা করার সময় মোট খরচে ডেলিভারি ধরুন।'],
      'banglish' => ['Khoroch compare korle total-e delivery dhorun.'],
      'mixed' => ['খরচ compare করার সময় মোট খরচে delivery ধরুন।']
    },
    occasion: {
      'en' => ['For an occasion, check the dress code and choose something comfortable.'],
      'bn' => ['অনুষ্ঠানের পোশাকের নিয়ম দেখে আরামদায়ক কিছু বেছে নিতে পারেন।'],
      'banglish' => ['Occasion-er dress code dekhe comfortable kichu choose korun.'],
      'mixed' => ['অনুষ্ঠানের dress code দেখে আরামদায়ক কিছু বেছে নিন।']
    }
  }.freeze

  def initialize(question:, language:)
    @language = language
    @focus = focus(question)
    @question = question[0, 280] unless SENSITIVE.match?(question) || Plugent::KnowledgeText.private?(question)
  end

  def request(segments)
    { question: @question, focus: @focus, facts: facts(segments), allowed_frames: FRAMES.fetch(@language), general_advice: advice_options }.compact
  end

  def render(output, segments)
    plan = parse(output)
    return unless plan

    verified = facts(segments)
    clauses = plan.fetch('clauses')
    return unless plan.fetch('sources').sort == verified.keys.sort && valid_slots?(clauses, verified.keys)

    render_plan(clauses, verified)
  end

  def render_plan(clauses, verified)
    rendered = clauses.map { |clause| render_clause(clause, verified) }
    return if rendered.any?(&:nil?)

    openers = rendered.filter_map(&:last)
    text = rendered.map(&:first).join(' ')
    text if valid_prose?(text, openers, verified.values)
  end
  private :render_plan

  def local_advice
    advice_options.first if @focus == :repair
  end

  def unconfirmed_offer
    return unless @focus == :offer

    notice = {
      'en' => 'I can’t confirm an offer from the shop’s published information.',
      'bn' => 'দোকানের প্রকাশিত তথ্য থেকে এই অফার নিশ্চিত করতে পারছি না।',
      'banglish' => 'Shop-er published info theke offer ta confirm korte parchi na.',
      'mixed' => 'Shop-এর published তথ্য থেকে এই offer confirm করতে পারছি না।'
    }
    "#{notice.fetch(@language)} #{advice_options.first}"
  end

  private

  def focus(question)
    return :repair if REPAIR.match?(question)
    return :offer if OFFER.match?(question)
    return :comparison if COMPARISON.match?(question)
    return :occasion if OCCASION.match?(question)
    return :delivery if DELIVERY.match?(question)

    :general
  end

  def advice_options
    ADVICE.fetch(@focus, {}).fetch(@language, [])
  end

  def facts(segments)
    segments.each_with_index.to_h { |segment, index| ["F#{index + 1}", segment] }
  end

  def valid_slots?(clauses, ids)
    slots = clauses.flat_map { |clause| clause.scan(SLOT).flatten }
    slots.sort == ids.sort && clauses.count { |clause| SLOT.match?(clause) } >= clauses.size - 1
  end

  def parse(output)
    return unless output.is_a?(String) && output.bytesize <= 1_600

    plan = JSON.parse(output)
    plan if valid_plan?(plan)
  rescue JSON::ParserError
    nil
  end

  def valid_plan?(plan)
    plan.is_a?(Hash) && plan.keys.sort == %w[clauses sources] && strings?(plan['clauses'], 1..6) && strings?(plan['sources'], 0..5)
  end

  def strings?(value, count)
    value.is_a?(Array) && count.cover?(value.size) && value.all?(String)
  end

  def render_clause(raw, verified)
    clause = raw.strip
    return [clause, nil] if advice_options.include?(clause)

    match = /\A(.*?)\s*\{\{(F[1-5])\}\}[.।]?\z/.match(clause)
    return unless match

    opening, id = match.captures
    return unless opening.empty? || FRAMES.fetch(@language).include?(opening)

    sentence = [opening.presence, verified.fetch(id)].compact.join(' ')
    sentence = "#{sentence}." unless sentence.match?(/[.?!।]\z/)
    [Plugent::Assistant::ReplyTemplates.finish_sentence(sentence, @language), opening.presence]
  end

  def valid_prose?(text, openers, segments)
    return false if text.length > 650 || text.count('?？') > 1 || openers.uniq != openers

    Plugent::Assistant::ClaimNumbers.call(text) == Plugent::Assistant::ClaimNumbers.call(segments.join(' '))
  end
end
