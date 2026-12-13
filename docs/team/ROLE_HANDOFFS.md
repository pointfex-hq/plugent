# Track handoffs

> Earlier track handoffs. Confirm current assignment and dependencies in GitHub before acting on any row. [Current status and evidence](STATUS.md#start-here)

Keep the shared [workflow](../../plan/team-workflow.md). Use the exact local command in [How to run](HOW_TO_RUN.md) when a row names a probe or review runner.

| Track | Original assignment | Original check |
| --- | --- | --- |
| A · integration | Publish the reviewed baseline after approval, assign the next tickets, and verify provider and host approvals. [Status](STATUS.md) | Cross-check Gate 1 Go at `cbdff1f` and record the distinct Phase 1 and release sign-offs. [Next tickets](OPEN_ISSUES.md#next-tickets-in-dependency-order) |
| B · data | Verify runtime role and review the zone mapping. [Mapping](../../PlugentBrain/config/plugent_delivery_zones.json), [retrieval](../../PlugentBrain/app/services/plugent/assistant/retrieval.rb) | Run `plugent_p203_probe.rb`; compare the same SKU across two fake shops and check the Staff denial. |
| C · Rails | Implement the Phase 2 typed Interpreter seam (T1). Preserve guards and reply behavior. [Architecture](ARCHITECTURE_OVERVIEW.md#interpreter-contract) | Run focused specs, all 152 ordinary rows, and the payment and M058 checks. |
| D · Vue and QA | Curate the 30–50 fresh fictional conversations and compare rules with the candidate. [Phase 2 scope](../../plan/02-ai-product-discovery.md#phase-2-answer-quality-follow-up) | Score full conversations for correct facts, clarifications and handoff. Run the [Test Chat browser walkthrough](TEST_CHAT.md) for desktop and 360 px, Owner/Staff and shop isolation. |
