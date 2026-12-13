# Acceptance criteria

[Improvement plan](README.md) · [Steps 01–25](../phase-2-remaining.md) · [Team status](../../docs/team/STATUS.md)

## Engineering evidence

- **2.5** Require the [A–G checks](2.5-engine-reliability.md), including 20 offline cases, isolation, unchanged spending totals after Redis reset, no duplicate dispatch and profile switch and rollback on two workers. An unresolved live 400 remains visible even if scripted tests pass.
- **2.6** Verify the [correction scenario](2.6-conversational-intelligence.md) and variants. Reject unsupported claims, stale selections, cross-shop data and false staff notifications.

## Independent and release evidence

- Build roughly 50 development cases around multilingual corrections, outage behavior, material follow-up, totals, missing knowledge, tenant isolation, rollback and faults. Count the 20 offline questions within the set. Report useful replies, safe deferrals, wrong answers and losses separately.
- Keep #11 and #19 separate, each with its own 12 fresh cases or conversations under its existing protocol. Verify #15 evaluation setup. Require fluent independent scoring, at least 80% at 4/5 or higher and zero critical invented facts or private disclosures. Never tune on independent holdouts.
- Rehearse #49 with a scripted provider on the target host. Record 100 turns across 50 concurrent conversations, zero losses, mean first reply under 10 seconds and at least 95 within 30 seconds, recovery and deletion results. Label the provider and latency assumptions. A scripted run does not prove live capacity or automatically close #49. Report any authorized live probes separately.
- Keep photo matching optional and disabled for unreliable cases. Use existing permission-cleared images for small checks only. No architecture change or mandatory 40-image trial. Preserve the independent 120-positive and 120-negative gate, at least 102 top-three hits, at most six false accepts and zero ineligible results. Text-only acceptance requires an explicit owner scope decision.
- Before customer use, PostgreSQL must own durable turn identity, ordered conversation state, staff control and accepted history. Validate current membership, policy and relevant fact revisions in the commit transaction with participating writers or equivalent concurrency controls. Keep model calls outside locks. Require a durable delivery outbox, channel deduplication and takeover checks before sending. Prove recovery after crashes and edits. Verify provider retention, training terms, permissions and realistic capacity before customer data leaves Rails. Stop before #50 owner sign-off.
