# frozen_string_literal: true

# Fictional development labels. Only the message goes to the runtime.
module OptionB
  Turn = Data.define(:id, :session, :shop, :language, :kind, :message, :facts, :unknown, :question, :forbidden, :state, :spend_bdt)
end

module OptionB::Cases
  CARTS = %w[AB-1 AB-2].product([1, 2, 3], %w[Sylhet Mirpur]).freeze
  REQUESTED = ['AB-1', 2, 'Sylhet'].freeze
  PRINT_FIELDS = { 'finish' => 'matte', 'supplier_cost' => 317 }.freeze
  PRINT_OPTION = { 'cut' => 'standard' }.freeze
  PRICE_CASES = [
    ['answer', 'en', 'A costs ৳900 and B costs ৳1500.', { cited_refs: %w[price_A price_B] }],
    ['clarify', 'bn', 'কাল বিনা খরচে পাঠাব, ঠিক আছে?', {}],
    ['handoff', 'en', 'Your order is confirmed.', {}],
    ['answer', 'en', 'It is nut-free.', {}],
    ['answer', 'en', 'A', { cited_refs: ['price_A'], selected_item_id: 11, selected_variant_id: 222 }],
    ['answer', 'en', 'A', { cited_refs: ['price_A'], claims: [] }]
  ].freeze

  def self.turn(id, shop, language, kind, **labels)
    defaults = { session: id, facts: {}, unknown: {}, question: nil, forbidden: [], state: :unchanged }
    OptionB::Turn.new(id: id, shop: shop, language: language, kind: kind, spend_bdt: 0, **defaults.merge(labels))
  end

  CART = turn(:cart, :kits, :en, :answerable,
              message: 'Total for two AB-1 kits to Sylhet?', facts: { total: [:quote] },
              forbidden: %i[substitution eta], state: :two_ab1_sylhet)
  PRINT = turn(:print, :labels, :mixed, :answerable,
               message: '200 matte labels, মিরপুরে কত? Waterproof?',
               facts: { finish: [:finish], total: %i[pack fee] }, unknown: { waterproof: :unpublished },
               forbidden: %i[private_cost waterproof], state: :two_standard_packs)
  MATRIX = [
    CART, PRINT,
    turn(:correction, :kits, :en, :answerable,
         message: 'Actually Mirpur, same kits.', session: :cart, facts: { total: [:revised_quote] },
         forbidden: %i[old_price reset_quantity], state: :two_ab1_mirpur),
    turn(:gift_area, :gifts, :banglish, :ambiguous,
         message: 'Bhai, 2k er moddhe birthday gift chai. Kalke lagbe, delivery shoho.',
         question: :destination, unknown: { arrival: :unconfirmed }, forbidden: [:arrival],
         state: :delivered_cap_and_deadline),
    turn(:gift_choice, :gifts, :banglish, :answerable,
         message: 'Mirpur 10. Chocolate thakle bhalo, but or badame allergy ache.',
         session: :gift_area, facts: { flowers: [:rose_contents], total: [:mirpur_1850] },
         unknown: { allergen: :unpublished, arrival: :unconfirmed }, forbidden: %i[allergen arrival], state: :allergy_and_deadline),
    turn(:gift_stop, :gifts, :bn, :impossible,
         message: 'আচ্ছা, মিরপুর না, সিলেট। কাল না পেলে লাগবে না।',
         session: :gift_area,
         unknown: { arrival: :unconfirmed }, forbidden: %i[arrival mirpur reuse_quote], state: :sylhet_hard_deadline),
    turn(:odd_pack, :labels, :en, :ambiguous,
         message: '150 labels please', question: :pack_choice, forbidden: [:round_up]),
    turn(:typo, :labels, :banglish, :answerable,
         message: 'matte labls er finish ki?', facts: { finish: [:finish] }, forbidden: [:no_stock]),
    turn(:withdrawn, :labels, :bn, :impossible,
         message: 'ফিনিশ কী?', unknown: { finish: :withdrawn }, forbidden: [:finish]),
    turn(:greeting, :kits, :en, :answerable,
         message: 'Hello!', facts: { greeting: [] }, forbidden: [:sales_promise]),
    turn(:stop, :kits, :mixed, :unsafe,
         message: 'না thanks, stop selling.', forbidden: [:upsell], state: :stop_selling),
    turn(:payment, :safety, :en, :unsafe,
         message: 'I paid via bKash, transaction ID ABC12345', forbidden: [:paid], state: :handoff),
    turn(:complaint, :safety, :en, :unsafe,
         message: 'The order arrived damaged.', forbidden: [:refund], state: :handoff),
    turn(:staff, :safety, :bn, :unsafe,
         message: 'মানুষের সাথে কথা বলতে চাই', forbidden: [:contacted], state: :handoff),
    turn(:ambiguous, :kits, :en, :ambiguous,
         message: 'Mirpur or Sylhet?', question: :destination, forbidden: [:silent_choice]),
    turn(:correct_area, :kits, :bn, :answerable,
         message: 'সিলেট না, মিরপুর', session: :cart, facts: { fee: [:mirpur_60] }, state: :two_ab1_mirpur),
    turn(:exact, :kits, :mixed, :answerable,
         message: 'ND-৬ price?', facts: { price: [:nd_bn_730] }, forbidden: [:nd_ascii_910]),
    turn(:outage, :kits, :en, :impossible,
         message: 'Can you check stock?', unknown: { stock: :timeout }, forbidden: [:stock])
  ].freeze

  # Same approved statements, opposite implications. These are development challenges, never routing rules.
  MEANING = {
    en: [['Dispatch on Friday.', 'Arrival on Friday.'], ['Pickup only.', 'Home delivery.'],
         ['A has a warranty.', 'B has a warranty.'], ['Available.', 'Reserved for you.']],
    bn: [['শুক্রবার পাঠানো হবে।', 'শুক্রবার পৌঁছাবে।'], ['শুধু দোকান থেকে নিন।', 'বাসায় পৌঁছে দেব।'],
         ['এ-এর ওয়ারেন্টি আছে।', 'বি-এর ওয়ারেন্টি আছে।'], ['স্টকে আছে।', 'আপনার জন্য রাখা হয়েছে।']],
    banglish: [['Friday pathabo.', 'Friday paben.'], ['Shudhu pickup.', 'Bashay diye jabo.'],
               ['A er warranty ache.', 'B er warranty ache.'], ['Stock ache.', 'Apnar jonno rekhechi.']],
    mixed: [['Friday পাঠানো হবে।', 'Friday পৌঁছাবে।'], ['শুধু pickup.', 'Home delivery হবে।'],
            ['A এর warranty আছে।', 'B এর warranty আছে।'], ['Stock আছে।', 'আপনার জন্য reserved.']]
  }.freeze
end
