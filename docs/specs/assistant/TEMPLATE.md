# SNN — Feature title

**Status:** Proposed / In progress / Locally verified / Pilot verified / Released  
**Source revision:** `<git commit>`  
**Owner:** `<contract, schema, UI and integration owners>`  
**Related:** [architecture](../../SPEC_DRIVEN_ASSISTANT_ARCHITECTURE.md), current system map, roadmap row, relevant B-step and code/test files.

Read [shared contracts and gates](CONTRACTS_AND_GATES.md) first. Reuse the existing B21 wire contract; keep authenticated TurnDecision server-owned. Add case IDs and requirement-to-fixture/test mapping before marking implementation readiness.

## Buyer outcome

State what the buyer can do or receive, including a useful partial answer. State what triggers a buyer question, an Owner handoff, a boundary reply and suppression. Distinguish current behavior from the target.

## Invariants and scope

List authenticated tenant, Owner publication, current evidence, exact money, accepted-turn, privacy, transport and budget rules that apply. Name excluded changes and dependent specs.

## Contract

Define versioned input/output JSON shape, required fields, error/reason codes, source IDs and revisions, timeout, idempotency and replay. Specify which data is authoritative and which is a retrieval hint. Identify DB migration and UI/API effects.

## Acceptance cases

| Case ID | Fictional setup and buyer message | Expected outcome and visible reply facts | Required negative assertion | Test or harness path |
|---|---|---|---|---|
| SNN-01 | ... | ... | ... | ... |

Include English, Bangla, Banglish, multi-shop isolation, follow-up correction, expired/hidden evidence, partial answer, provider failure, cancelled turn and Owner takeover where relevant. A `MUST` without an executable case blocks implementation readiness.

## Implementation slices

List exact source entry points, contract change first, then schema/migration, engine, API, Owner/Platform UI, flags, metrics and rollback. Keep unrelated work out. Coordinate schema timestamps and restricted grants with the schema owner.

## Evaluation and gates

Record current control and candidate on the **same frozen cases**: supported complete answers, useful partials, unnecessary clarification/handoff, unsupported claims, retrieval recall, p50/p95, tool/model calls and cost. Name the minimum acceptable change after measuring the baseline. Run focused tests, disposable local regression, English/Bangla narrow-screen UI, API denial, tenant and stale-turn tests. Record failures. Live provider/customer tests require their own authorization.

## Decision log and status evidence

Record dated decisions with alternatives and reasons. When status changes, record commit, test commands, actual result, reviewer and remaining limits. Update `README.md`, `AGENTS.md`, `docs/SYSTEM.md` and `docs/ROADMAP.md` together at completion.
