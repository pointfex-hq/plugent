# Plugent team workflow

For [Phase 2 improvements](phase-2-improvements/README.md), one assigned member owns 2.5 through A–G. Review diagnostic evidence after A before starting B.

> **Use current dev for new branches. Historical branches apply only to pinned reruns.** [Current team status](../docs/team/STATUS.md#start-here) · [Remaining Phase 2 plan](phase-2-remaining.md) · [Open issues](../docs/team/OPEN_ISSUES.md)

**Earlier checkpoint.** Gate 1 Go was recorded at `cbdff1f` on `pramit/plugent-gate1-phase1-handoff` after the independent Linux Mint run passed at `f498779a8875ef313f4e00194b41b5f83b067090`. The report did not name the independent runner. Keep the recorded result and review Phase 1 contract sign-offs and integration separately. [Decision](gate-1/GO-NO-GO.md) · [Sign-off](gate-1/API-DB-SIGNOFF.md)

Read the [Main SRS](<Plugent Main SRS by Team Pointfex.md>), [architecture](../docs/team/ARCHITECTURE_OVERVIEW.md), [team status](../docs/team/STATUS.md) and [next tickets](../docs/team/OPEN_ISSUES.md#next-tickets-in-dependency-order). A names the owner and reviewer for each track and supplies a tested starting SHA. Teammates and coding agents use the [task entry](../PlugentBrain/AGENTS.md#plugent-task-entry) before editing.

## Gate 1 evidence and integration

1. Use the [recorded Gate 1 verdict](gate-1/GO-NO-GO.md) and pinned SHA when citing foundation evidence. The [clean-run guide](gate-1/README.md) remains the reproduction procedure for a fresh test or a new candidate.
2. B, C and D submit the Phase 1 tenant, API and browser approvals. A records the accepted integration SHA separately. Later phase work follows the current status and named review baseline.
3. Use local commits while preparing a review. A push requires the branch owner's approval. Share the diff, verification, and secret/data scan first. A reviewed PR governs integration into `dev`. Any promotion to `main` goes through release review.


## Assignments and handoffs

| Phase | A · lead and integration | B · data and isolation | C · Rails and domain | D · Vue and QA | Demonstration for phase acceptance |
| --- | --- | --- | --- | --- | --- |
| [1 · Foundation](01-foundation.md) | Fix both Compose builds (C01), integrate the first slice, prepare provider accounts. | Own schema, RLS, private media and compatibility inventory (C04). Supply tenant fixtures. | Publish create/list payloads and errors to D, implement endpoints, wizard and CSV. Replace stale Hub specs (C02). | Mock the agreed payload, then connect live create/list. Check account switching, branding, email and narrow screens (C03). | First show an Owner creating and listing an item with a second business denied access. Then complete two-business setup, knowledge, private media and Bangla CSV acceptance. |
| [2 · Grounded assistant](02-ai-product-discovery.md) | Review approved provider configuration, evaluate latency and usage, integrate Test Chat. | Deliver active tenant-scoped retrieval and private photo fixtures. | Own the Gemini adapter, read-only tools, quotas and fallback (C05). Give D reply and error fixtures. | Build Test Chat, exercise Bangla, English and Banglish, photo match, no-match and provider failure. | Verify answers against catalogue facts, test foreign and hidden items, and record photo, latency and cost results. |
| [3 · Channels and handoff](03-meta-inbox-handoff.md) | Deliver team-image staging before deployment (C07). Own Meta app access, test assets and approval status (C08). | Verify signatures, tenant binding, event deduplication and release permissions. | Deliver channel adapters, manual reply, AI pause/resume and race handling. Supply error cases to D. | Replace hosted status links (C06). Demonstrate setup, waiting, takeover and resume on each required channel. | Show real send/receive and handoff evidence per channel. Record outstanding permissions against the affected channel. |
| [4 · Commerce and pilot](04-orders-pilot.md) | Own rollback, pilot coordination and final evidence (C09). | Own stock/slot locking, idempotency constraints and a verified restore. | Implement explicit confirmation, Pending COD orders, booking and receipt retry. | Verify branded totals, receipts, status history and pilot dashboards. | Prove one confirmation creates one order or booking, including retries and last-unit contention. Run two different businesses through the pilot and check all applicable SRS acceptance criteria. |

For the first slice, B, C and D agree on the fields, role behavior, errors and one example response before coding against them. D can work from that fixture while B and C implement. C hands D tested endpoints. D runs the real browser flow and A verifies the integrated result. If a fifth member is available, D assigns a separate presentation-only task with named screens and files. D reviews its PR before integration.

## Review and merge for every phase

1. Take one ticket from the phase plan. Record owner, reviewer, SRS IDs, cleanup IDs, dependency and expected user-visible result. Use the starting SHA named by A. After phase integration, use the accepted `dev` baseline. Coordinate shared schema, API and fixture changes before editing.
2. After push approval, open a focused PR into `dev` with the tested SHA, changed interfaces, test commands/results and remaining issues. Update the cleanup register with evidence for every affected row. B reviews database and isolation changes, C reviews API contracts, D reviews UI behavior, and A reviews build and release changes. Use a second member to review the author's own area.
3. Merge reviewed dependencies first, then their consumers. Refresh dependent branches and rerun affected checks on the integrated revision. A links that revision, the phase demo, the in-scope SRS results and the cleanup evidence in the phase plan. Record failures with an owner and retest. Open required checks keep that phase exit pending.
4. Start the next phase from the accepted integration revision. At Phase 4, use the [deployment and MVP guide](<Plugent Deployment and MVP Acceptance Guide.md>) for release evidence. A records the team's release decision and pilot sign-offs. Any promotion to `main` is a separate approved release PR.
