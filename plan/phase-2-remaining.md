# Remaining Phase 2 work

> **Planning reference.** [Current team status](../docs/team/STATUS.md#start-here) · [Remaining Phase 2 plan](phase-2-remaining.md) · [Open issues](../docs/team/OPEN_ISSUES.md)

**Engineering plan v4 · 15 December 2026.** This expands Phase 2 of the [four-phase roadmap](README.md#four-phases). The numbers below are planning references, not GitHub issue numbers or new release approvals. Check [current delivery](../docs/team/STATUS.md) and [open issues](../docs/team/OPEN_ISSUES.md) before taking a task.

The priority is useful seller replies when model capacity is limited. Keep development in Owner Test Chat using fictional data. Reuse the existing Rails tools, authorization, evidence validation, Redis commit and handoff boundaries.

## 2.5 · Reliability (merged into `dev` at `7360278`, `#61` closed)

Follow the [v4 improvement plan](phase-2-improvements/README.md) and [2.5 assignment sequence](phase-2-improvements/2.5-engine-reliability.md). PRs A–G (`#62`–`#68`, PRs `#81`–`#88`) are merged into `dev` and closed; Phase 2.7 integrated dispatch ordering and exercised worker interruption locally. Provider reliability and acceptance remain open.

| Step | Work | Evidence for review |
| --- | --- | --- |
| 01 | Trace one accepted turn from POST through worker, tools, Redis and GET | Count calls, queue time, reservations and final outcome without sensitive payloads |
| 02 | Reproduce 429, HTTP 400, malformed output and timeout separately | Record sanitized failure category, retry hints and whether a tool already ran. Do not assume all failures are quota |
| 03 | Verify one approved model profile and disable automatic fallback | Replay identical tool contracts across adapters. Unapproved destinations get no traffic |
| 04 | Coordinate request and token capacity in Redis across workers and shops | Use short rate windows, enforce shop bounds and admit one active preview turn per session |
| 05 | Improve recovery within one deadline | Respect retry hints. Avoid blind retries on invalid requests or uncertain outcomes. One turn can commit only once |
| 06 | Answer clear, verified requests locally during outages | Recheck SKU, variant, price, stock and policy. Clarify ambiguous intent. Claim handoff only after recording it |
| 07 | Move spend authority to PostgreSQL using micro-BDT | Test concurrent caps, missing usage, billing boundaries and provider changes |
| 08 | Add Super Admin profile switching, rollback and pause | Verify redaction, kill switch, safe recovery and per-shop visibility |

## 2.6 · Seller conversations (merged into `dev` at `7360278`, `#69` closed)

Build on accepted memory and the existing recommendation evaluator. PRs `#89`–`#98` (`#70`–`#79`) are merged into `dev`; Phase 2.7 integrated knowledge-gap and conversation fixes.

| Step | Work | Evidence for review |
| --- | --- | --- |
| 09 | Resolve multiple intents and short message bursts | Preserve corrections and ordering. Safety and staff takeover bypass batching |
| 10 | Track references, preferences and unanswered questions | Switching items, stale selections, session expiry and cancellation leave no cross-shop or rejected history |
| 11 | Improve retrieval and ranking | Honor explicit caps and variant stock. Explain every recommendation from current facts |
| 12 | Apply seller tone and language settings | Tone never overrides policy, pricing or safety |
| 13 | Handle objections and alternatives | No invented discounts, scarcity, delivery guarantees or reservations |
| 14 | Plan bounded multi-tool reads | Verify quantity, variant, delivery and server-calculated totals. No transaction writes |
| 15 | Strengthen Bangla, Banglish, English and mixed-script continuity | Test informal wording, digits, corrections, terse follow-ups and explicit switches |
| 16 | Surface missing seller knowledge | Owner review precedes publication. No automatic promotion of customer or model statements |
| 17 | Improve escalation | Test waiting state, staff takeover, safe resumption and actual handoff confirmation. Channel notifications belong to Phase 3 |

## 2.7 · Small photo trial and acceptance

**16 December 2026 · Implementation merged, acceptance pending.** [#99](https://github.com/pointfex-hq/plugent/issues/99) has six completed packages. PRs [#109](https://github.com/pointfex-hq/plugent/pull/109)–[#114](https://github.com/pointfex-hq/plugent/pull/114) integrated them into `dev` at [`3bde6a5`](https://github.com/pointfex-hq/plugent/commit/3bde6a5420749005a9c1088c1932fc0ddd94257c). Remaining work covers [#105](https://github.com/pointfex-hq/plugent/issues/105) live reliability, [#107](https://github.com/pointfex-hq/plugent/issues/107) independent evaluation and [#108](https://github.com/pointfex-hq/plugent/issues/108) final evidence and owner sign-off.

The [offline handoff](phase-2-improvements/2.7-offline-handoff.md) covers Steps 19–20 and the local portion of Step 23. Step 18 visual scoring is excluded by the text-only decision. Step 21 [failed the live gate](phase-2-improvements/2.7-stage-f-retest.md). The [review packet](phase-2-acceptance/STEP22-REVIEW.md) is prepared and unscored.

| Step | Work | Evidence for review |
| --- | --- | --- |
| 18 | Keep photo suggestions optional and independently switchable | Use available permission-cleared examples. Disable suggestions for unreliable scenarios. No advanced vision rebuild |
| 19 | Automate regression checks with scripted providers | About 50 development cases including 20 offline cases across discovery, memory, pricing, languages, policy, failures, handoff and isolation. Keep holdouts separate |
| 20 | Simulate outages and races | Exercise provider failure, Redis and database issues, duplicated requests, settings changes and worker restart |
| 21 | Run representative live development probes | Require written approval for the model, data, request cap and spend cap. Report failed and successful turns separately |
| 22 | Obtain independent language review | Keep #11 and #19 separate. Score full conversations by language. Require at least 80% at 4/5 or higher and zero critical invented facts or private disclosures |
| 23 | Verify one integrated candidate on the target host | #49 requires 100 turns across 50 concurrent conversations, zero losses, mean first reply under 10 s, at least 95 within 30 s, deletion and recovery evidence |
| 24 | Reconcile implementation and documentation | Record exact tested tree, evidence and outstanding risks. Close only supported tickets |
| 25 | Owner decision on #50 | Stop before sign-off. No automatic promotion to main or customer activation |

### Photo trial boundary

Use existing permission-cleared development material where possible. Include clear products, alternate angles, changed lighting, lookalikes, wrong shop, unrelated and ambiguous photos. Report distinct images and repeated cases separately. Confirm that hidden, removed and foreign products never appear. Ask for clarification when unsure.

A small trial cannot satisfy the independent 120-positive and 120-negative gate. The existing gate requires at least 102 top-three hits, at most six false accepts and zero ineligible results. If the owner chooses a text-only pilot, document the decision, disabled features, residual risks and re-entry criteria in #50 before changing release scope. Keep reviewer images out of development.

## Maintaining the handoff

When a change lands, update the relevant architecture or contract, the status summary and the issue evidence in the same change. Link dated results rather than rewriting them. Reconcile the queue against GitHub after merging. Keep credentials, private datasets and raw customer traces out of the repository.
