# Track handoffs

Keep the shared [workflow](../../plan/team-workflow.md). Use the exact local command in [How to run](HOW_TO_RUN.md) when a row names a probe or review runner.

| Track | Pick up next | Exact check |
| --- | --- | --- |
| A · integration | Publish the reviewed baseline after approval, assign the next tickets, and verify provider and host approvals. [Status](STATUS.md) | Cross-check Gate 1 Go at `cbdff1f` and record the distinct Phase 1 and release sign-offs. [Next tickets](OPEN_ISSUES.md#next-tickets-in-dependency-order) |
| B · data | Verify runtime role and review the zone mapping. [Mapping](../../PlugentBrain/config/plugent_delivery_zones.json), [retrieval](../../PlugentBrain/app/services/plugent/assistant/retrieval.rb) | Run `plugent_p203_probe.rb`; compare the same SKU across two fake shops and check the Staff denial. |
| C · Rails | Finish wording, guards and the Test Chat contract. [Service](../../PlugentBrain/app/services/plugent/assistant/grounded_reply.rb), [contract](../P2-01_TEST_CHAT_CONTRACT.md) | Run `plugent_p203_probe.rb`, then the 152-case `plugent_p203_review.rb` without holdout mode. |
| D · Vue and QA | Review the Test Chat panel and Bangla/Banglish wording. [Vue routes](../../PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent), [sample replies](../P2-03_SAMPLE_REPLIES.md) | Run `plugent_p203_review.rb` with `P203_RUN=samples`; then run the [Test Chat browser script](TEST_CHAT.md) for desktop and 360 px, Owner/Staff and shop isolation. |
