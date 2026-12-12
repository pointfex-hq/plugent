# frozen_string_literal: true

# Append to plugent_p203_review.rb in an isolated synthetic Rails runner.
abort 'Use the isolated synthetic P2 database only' unless ENV['POSTGRES_DATABASE'] == 'plugent_p202_probe'

class MessyV2
  REMEMBERED = { 'M003' => 'JACKET-02', 'M008' => 'SHIRT-01', 'M011' => 'JACKET-02', 'M017' => 'JACKET-02',
                 'M026' => 'HEADPHONE-01', 'M030' => 'HEADPHONE-01', 'M032' => 'HEADPHONE-01' }.freeze
  SHOP = { 'fashion' => 'A', 'general' => 'C', 'service' => 'D' }.freeze

  def run
    split = ENV.fetch('P203_MESSY_SPLIT')
    abort 'Invalid split' unless %w[dev locked].include?(split)

    review = P203Review.new
    rows = File.readlines(ENV.fetch('P203_MESSY_INPUT', '/tmp/plugent-messy-v2.jsonl'), encoding: 'bom|utf-8').map { |line| JSON.parse(line) }
    rows.select { |row| row.fetch('split', split) == split && (row.fetch('id').delete_prefix('M').to_i % 3 == 0) == (split == 'locked') }.each do |row|
      evaluate(review, row)
    end
  end

  def evaluate(review, row)
    id = row.fetch('id')
    if id == 'M058'
      puts JSON.generate(id: id, excluded: 'pending_safety_wording')
      return
    end

    message = row.fetch('message')
    remembered = REMEMBERED[id]
    context = remembered ? { remembered: remembered } : {}
    context[:remembered_pair] = %w[SHIRT-01 POLO-01] if id == 'M018'
    event = if message.start_with?('[VOICE NOTE') then 'voice'
            elsif message.start_with?('[PHOTO') then 'attachment'
            else 'text'
            end
    session = SecureRandom.uuid
    args = { context: context, conversation_key: session, event: event }
    result = review.send(:answer, SHOP.fetch(row.fetch('shop_type')), message, **args)
    second = if %w[M012 M013 M049].include?(id)
               review.send(:answer, SHOP.fetch(row.fetch('shop_type')), 'Delivery to this area still unclear, how much?', **args)
             end
    puts JSON.generate(id: id, language: row.fetch('language'), shop_type: row.fetch('shop_type'),
                       result: result.slice(:outcome, :reason_code, :reply_text, :sources, :handoff, :metrics),
                       followup: second&.slice(:outcome, :reason_code, :reply_text, :sources, :handoff))
  end
end

MessyV2.new.run
