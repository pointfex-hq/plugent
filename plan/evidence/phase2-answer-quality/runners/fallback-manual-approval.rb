# frozen_string_literal: true

abort 'Use fictional fixtures only' unless ENV['POSTGRES_DATABASE'] == 'plugent_quality_stage'
abort 'Clear provider credentials' if ENV.values_at('GEMINI_API_KEY', 'GROQ_API_KEY', 'OPENAI_API_KEY').any?(&:present?)

PROVIDER = Struct.new(:requests).new([])
Plugent::PreviewTurnJob.queue_adapter = :inline
helpers = File.read('/tmp/fallback-owner-workflow.rb').split(/^owner = User.find\(1\)$/, 2).first
eval(helpers, binding, '/tmp/fallback-owner-workflow.rb')

workflow = FictionalOwnerWorkflow.new(User.find(1))
workflow.model_enabled(false)
knowledge_path = '/knowledge'
paragraph = 'P2-DHK-TAN দাম ৳999. DEMO-818 er jonno hanger included. ' \
            'Saffron fitting receipt policy: receipt photocopy is allowed. Eid offer next Friday ends maybe.'
note = 'Saffron fitting receipt policy: receipt photocopy is allowed.'
question = 'Saffron fitting receipt?'
raise 'Reviewed excerpt must come from the original suggestion' unless paragraph.include?(note)

rows = workflow.request(:get, knowledge_path, 200).fetch('data')
# Correct the combined fixture saved by the earlier run instead of leaving it published.
rows.select { |row| row.fetch('body') == paragraph && row.fetch('active') }.each do |row|
  workflow.request(:patch, "#{knowledge_path}/#{row.fetch('id')}", 200, { revision: row.fetch('revision'), active: false })
end
draft = workflow.request(:post, knowledge_path, 201, { title: 'Saffron fitting receipt policy', body: note, kind: 'faq', active: false }).fetch('data')
before = workflow.turn(question)
hidden = workflow.turn('Copper Finch?')
published = workflow.request(:patch, "#{knowledge_path}/#{draft.fetch('id')}", 200,
                             { revision: draft.fetch('revision'), active: true }).fetch('data')
approved = workflow.turn(question)
log_reply('edited_draft_before_approval', 'local', before)
log_reply('edited_draft_after_approval', 'local', approved)
log_reply('private_content_check', 'local', hidden)
source = approved.fetch('sources').first
pass = before.fetch('sources').empty? && hidden.fetch('sources').empty? &&
       source && Base64.urlsafe_decode64(source.fetch('id')) == "faq:#{published.fetch('id')}" &&
       approved.fetch('reply_text').include?('receipt photocopy is allowed') &&
       approved.fetch('reply_text').exclude?('৳999') && approved.fetch('sources').one?
check('Owner-edited draft appeared only after approval and private content stayed out', pass)
abort 'Edited approval test failed' unless pass
