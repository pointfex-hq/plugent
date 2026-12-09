# Track handoffs

Keep the shared [workflow](../../plan/team-workflow.md). Use the exact local command in [How to run](HOW_TO_RUN.md) when a row names a probe or review runner.

| Track | Pick up next | Exact check |
| --- | --- | --- |
| A · integration | Coordinate Gate 1, capture the approved baseline and confirm Gemini plan/limits. [Go/No-Go](../../plan/gate-1/GO-NO-GO.md) | Run the [Gate 1 walkthrough](../../plan/gate-1/README.md#walkthrough-and-evidence) on `f498779`; record the full SHA. |
| B · data | Verify runtime role and review the zone mapping. [Mapping](../../PlugentBrain/config/plugent_delivery_zones.json), [retrieval](../../PlugentBrain/app/services/plugent/assistant/retrieval.rb) | Run `plugent_p203_probe.rb`; compare the same SKU across two fake shops and check the Staff denial. |
| C · Rails | Finish wording, guards and the Test Chat contract. [Service](../../PlugentBrain/app/services/plugent/assistant/grounded_reply.rb), [contract](../P2-01_TEST_CHAT_CONTRACT.md) | Run `plugent_p203_probe.rb`, then the 152-case `plugent_p203_review.rb` without holdout mode. |
| D · Vue and QA | Review the Test Chat panel and Bangla/Banglish wording. [Vue routes](../../PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent), [sample replies](../P2-03_SAMPLE_REPLIES.md) | Run `plugent_p203_review.rb` with `P203_RUN=samples`; then run the [Test Chat browser script](TEST_CHAT.md) for desktop and 360 px, Owner/Staff and shop isolation. |
