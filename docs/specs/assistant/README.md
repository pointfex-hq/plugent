# Assistant specifications

Use [the master implementation prompt](../../MASTER_IMPLEMENTATION_PROMPT.md) to execute the full sequence. The implementing agent creates `IMPLEMENTATION_STATUS.md` with actual baseline, cases and check results; it must not mark this proposed spec set implemented from the existence of a runbook.

**Status:** Partial offline implementation on `naim/beta-planning-implementation`, 2026-12-21; [actual execution status](IMPLEMENTATION_STATUS.md). S01/S02/S03/S05/S07 have narrow tested changes; no full spec is complete. Read the [architecture](../../SPEC_DRIVEN_ASSISTANT_ARCHITECTURE.md), [foundation plan](../../CHANNEL_NEUTRAL_ASSISTANT_FOUNDATION.md), [current system map](../../SYSTEM.md) and repository `AGENTS.md` before implementation.

| ID | Spec | Status | Primary dependency |
|---|---|---|---|
| S01 | [Answerability and selective handoff](S01_ANSWERABILITY.md) | S01-10 tested; S01-03 evidence layer tested; remaining fixtures and gates pending | B09/B21 and accepted preview |
| S02 | [Durable continuity and outbox](S02_CONTINUITY.md) | Owner transcript projection tested; durable accepted state/outbox pending | S01 internal mapping; schema owner |
| S03 | [Rewrite and scoped coverage](S03_REWRITE_COVERAGE.md) | Opt-in full body/qualifier preservation tested; rewrite and cursor coverage pending | S01; current preview fixtures suffice for development |
| S04 | [Hybrid text retrieval](S04_HYBRID_RETRIEVAL.md) | Proposed experiment; cases written | S03, B09; optional for small catalogues |
| S05 | [Two caches and accounting](S05_CACHING.md) | Cached-token metadata parser tested; response cache pending | Response reuse: S01/S03; provider telemetry independent |
| S06 | [Channel adapters and takeover](S06_CHANNELS.md) | Proposed mock integration; cases written | S01/S02; retrieval/cache optimizations optional |
| S07 | [Token efficiency](S07_TOKEN_EFFICIENCY.md) | S07-10 prefix and byte measurement tested; total token gates pending | Current preview; optional S05 cache/S02 continuity |

Create a new spec from [TEMPLATE.md](TEMPLATE.md). Every `MUST` needs a fictional offline acceptance case, named test/harness path, and evidence when the work is marked locally verified. Compare the same frozen case set before and after changes; record both helpfulness and incorrect-claim failures. Keep proposed, implemented, locally tested, live provider tested and customer-ready status separate.

The spec controls **behavior and boundaries**. It does not override Owner publication, tenant permissions, read-only assistant access, exact quote arithmetic, accepted-turn checks or the separate authorization required for provider spend and external messages. This run uses the user-selected `naim/beta-planning-implementation` branch; no channel is enabled.


[Shared contracts, evaluation and operations](CONTRACTS_AND_GATES.md) defines wire/internal mappings, retention, acceptance metrics, capacity assumptions and rollout. [Planning audit](PLANNING_AUDIT.md) records the gaps corrected in revision 2 and the remaining implementation evidence. Case tables remain designs except the cases explicitly linked to executed tests in the ledger. Dependency order permits S03 and provider telemetry on current fixtures; S04 and S05 are not prerequisites for channel correctness.

[Sales resilience](SALES_RESILIENCE.md) maps the supplied sales-aware fallback/handoff prompt to current source, proof and remaining inquiry/notification gates.
