# Plugent master implementation prompt

**Status:** Execution in progress on the user-selected `naim/beta-planning-implementation`, 2026-12-21; [actual results](specs/assistant/IMPLEMENTATION_STATUS.md). Planning baseline `6b61d8e`; actual implementation baseline must be refreshed from `dev-next`. The instructions below describe work for an AI coding agent; saving this document does not run them or authorize a live provider/channel. Continuing purpose: one entry point for the S01–S07 transformation and resumable evidence.

Copy the following prompt into an AI coding agent opened at this repository. Keep the referenced planning files available in the implementation checkout. The short invocation at the end can be used when the agent can already read this file.

---

You are the implementation owner for Plugent. Implement the requested transformation in the existing repository using the feature specifications below. Work through the authorized local implementation and verification; do not stop after producing another plan or scaffolding. Make small coherent changes, fix the failures you introduce, preserve existing user work and keep implementation evidence current. Do not claim a feature works until its relevant checks have actually run.

## Product outcome

Build one autonomous shop assistant core usable from Owner Test Chat and mock Messenger, WhatsApp and website adapters. A buyer should receive a useful current answer for price, availability, applicable policy, exact quote, comparison and product recommendation. Remember accepted buyer choices and preferences for follow-ups. A birthday-gift request from a small published catalogue should get reasoned suggestions without an unnecessary budget question or Owner intervention.

Ask the buyer when an essential buyer choice is ambiguous. Give supported partial information when the rest is unresolved. Use human handoff for explicit human requests, human-only actions or a genuine Owner-resolvable gap after relevant approved reads. Handle unrelated input politely. A provider outage gets verified recovery or an honest retry response, not an invented shop fact or automatic Owner task.

Improve retrieval and token efficiency based on measured misses and waste. Preserve natural English, Bangla and Banglish. Optimize total tokens/cost per useful turn across all attempts, not only the final message. The Owner approves published shop facts; the software checks routine replies automatically.

## Repository authority and starting state

1. Verify repository root, branch, HEAD, remotes and tracked/untracked changes. Read applicable `AGENTS.md` files. Never print secrets. Preserve pre-existing edits, including planning documents and `.vscode/` content.
2. Read `README.md`, the relevant rows of `docs/SYSTEM.md` and `docs/ROADMAP.md`, then `docs/specs/assistant/README.md` and `CONTRACTS_AND_GATES.md`. Use `PLANNING_AUDIT.md` for known gaps. Read the architecture/foundation once for context; thereafter load only the active spec and matching B-step. Do not repeatedly send every document into model context. Consult `docs/TRANSITION.md` only for actual migration work.
3. Feature work branches from updated `dev-next` and targets it; `main` is for reviewed releases and old `dev` stays available for reproduction. Fetch and inspect upstream before selecting an implementation baseline. A dirty planning checkout must not be switched/reset to do this: use a separate worktree/checkout and transfer only the reviewed planning files, preserving their original copies. Do not transfer secrets or unrelated local configuration. If upstream differs, record the compatibility assessment and adjust the active spec against current code.
4. Planning source revision `6b61d8e` is historical context, not an instruction to overwrite newer code. Do not run destructive resets, broad rewrites or delete user data. Do not install unrelated databases/frameworks. Keep the core in PlugentBrain, using the existing Rails/Vue/Postgres/Redis/Sidekiq stack and Active Storage boundary.
5. Inspect existing provider, database and local-stack mode before startup. Use `ops/local` and `scripts/local.cjs` according to README. Work offline with fictional data and scripted provider responses. Do not resume a previously live stack without switching it to the documented offline profile. Do not open public tunnels, send customer messages, call paid/free external AI APIs, enable photo matching, run independent holdouts, push/merge or deploy under this prompt. These require separate explicit authorization. API keys being available is not that authorization.

## Supplied sales-resilience prompt

Apply [sales resilience](specs/assistant/SALES_RESILIENCE.md) alongside S01/S02/S06. Provider failure, unresolved shop facts and explicit buyer intent are separate axes. Preserve meaningful unanswered input through the durable ingress/inquiry path when implemented. Only acknowledge inquiry persistence after its transaction commits; only acknowledge notification delivery after the channel receipt exists. Keep Owner tasks and takeover separate from operational retry. Reuse existing notification preferences and transport boundaries after inspecting their actual contracts; a buyer WhatsApp channel does not establish a configured Owner alert integration. The execution ledger records implemented versus pending inquiry/outbox cases.

## Requirements that every slice preserves

- Tenant identity and transport authority come from authenticated server context, never model/buyer-selected IDs.
- Only approved public shop records support seller claims. No draft/private/foreign data in model-visible evidence. B09 publication stays with the separate publisher identity; web/worker cannot publish or inherit migrator privileges.
- Exact money, quantities, variant identity, discounts, delivery applicability and totals use current calculator references. Vector search, prior replies and model confidence cannot authorize a price/stock/policy assertion.
- Keep stale-turn, cancellation, current-epoch, takeover, replay and final evidence rechecks. Proposed or rejected shopping deltas do not advance accepted memory. Real transport confirmation is distinct from a buyer reading a message.
- Reuse existing B21 `full`/`protected` contracts and their statement/occurrence/ref bindings. The server constructs TurnDecision, authenticated IDs, memory deltas and outbox intents. Do not build an unverified second output protocol.
- Keep explicit-human, complaint, payment-proof and emergency safeguards. Do not convert an informational policy question into a human action. Never invent contacts, completed handoffs or promises.
- Maintain Owner and separate Platform Admin experience. Platform access alone grants no shop data access. Disabled photo upload and cross-shop denial remain tested.
- Raw provider prose, rejected claims, secrets and sensitive buyer content do not enter aggregate logs, summaries, embeddings or shared response caches.

## Resumable work record

Use `docs/specs/assistant/IMPLEMENTATION_STATUS.md` as the durable execution record. If it does not exist, create it with actual implementation branch/base SHA, preserved input docs, active spec, requirements/case IDs, contracts/flags, files, exact checks and results, blockers and next concrete action. It is an execution ledger, not another architecture proposal. Do not mark future checks passed or turn narrative case tables into claimed executable proof.

At each meaningful completion, record the source revision or dirty diff identity, test command and exit/pass/fail/skip result, artifact location, UI evidence and remaining limits. Pin corpus and prompt/schema/tool versions for paired comparisons. Update `README.md`, `AGENTS.md`, `docs/SYSTEM.md`, `docs/ROADMAP.md` and active spec status together when a slice changes working behavior. Replace stale instructions; avoid piling up redundant handoffs.

## Execution sequence

| Slice | Read and implement | Completion required before moving on |
|---|---|---|
| 0. Inspect and baseline | S01 and S07; current code/tests and protected preview control | Identify real first blockers; version fictional cases with expected facts and forbidden actions; record baseline attempts/tokens or labeled estimates and failures. No live calls. |
| 1. Useful autonomous answers | `S01_ANSWERABILITY.md`, B21–B24, shared mapping | Materialize S01-01…18; implement the smallest evaluated improvement to answer/partial/question/handoff decisions and claim validation. Preserve control; candidate `full` route remains separately selectable. No blanket removal of guardrails. |
| 2. Durable continuity | `S02_CONTINUITY.md`, B19–B20 and relevant schema helpers | Materialize S02-01…07; ordered tenant-scoped turns, pending-vs-confirmed shopping delta, outbox receipts, crash recovery, duplicate prevention and takeover. Recording transport first. Fresh/upgrade/grants/restore proof for schema work. |
| 3. Rewrite and coverage | `S03_REWRITE_COVERAGE.md`, existing tool specs | Materialize S03-01…06; validated contextual extraction, multi-intent/provenance, relevant-result checks, scoped coverage, bounded continuation/full-source access. Correct exact SKU route remains usable when rewrite fails. |
| 4. Hybrid experiment | `S04_HYBRID_RETRIEVAL.md` | Materialize S04-01…06; optional derived text index in existing pgvector, restricted index worker, publication revision lifecycle and lexical fallback. Demonstrate a real fictional recall miss recovered without exact-claim regression. Keep disabled or omit promotion if no measured benefit. |
| 5. Reuse and accounting | `S05_CACHING.md` | Materialize S05-01…06; eligible response templates with fresh proof, computable tenant-scoped key, invalidation, safe bypass and validated provider cached-token parsing/ledger reconciliation. S04 promotion is not a prerequisite. |
| 6. Shared channel core | `S06_CHANNELS.md` | Materialize S06-01…06; Test Chat recording plus three mock adapters, authenticated mapping, echoes/human replies, receipts, rendering, opt-out/takeover and no unauthorized send. Actual platform integration remains gated. |
| 7. Token efficiency | `S07_TOKEN_EFFICIENCY.md`, with measurement started in slice 0 | Materialize S07-01…10; concise/stable prompt, focused tool projections, relevant accepted context and fewer redundant calls. Optional tool subsets/model reasoning changes need paired evidence. Preserve conditions, language quality and complete/partial answer rates. |
| 8. Integrated recovery and demo | OPS-01…06 and all relevant S01–S07 cases | Run complete fictional journeys, concurrent workers, revocation, deletion/restore, unknown sends, rollback and English/Bangla UI. Publish actual local evidence and remaining live/pilot gates. |

S03 experiments can start on existing accepted preview fixtures while S02 is being developed. S07 measurement and prompt cleanup can start before durable state or hybrid retrieval. Independent provider usage parsers can be tested before caching. Default to sequential execution with clear ownership of schema/routes/lockfiles; do not create unnecessary coordination overhead. When a feature is already implemented in newer `dev-next`, verify and reuse it rather than rebuilding it.

## Per-slice implementation loop

1. Inspect named source and connected tests; compare spec assumptions with the current checkout. Record conflicts with evidence and amend the spec narrowly before implementing consumers. Do not treat the document as proof that a feature is absent.
2. Assign the responsible contract/schema/UI roles using repository ownership. Coordinate migration timestamps and policy helpers with the actual schema owner. Record missing required coordination honestly; continue independent non-schema work rather than inventing approval or halting the whole effort.
3. Turn case designs into executable fictional fixtures with setup, accepted state, scripted provider/tool behavior, expected facts, allowed outcomes, forbidden claims/actions and test path. Map each normative requirement to a case. Include nonempty irrelevant tool results, no-tool unsupported first response, uncertainty wording rejection and provider timeout.
4. Freeze the comparison inputs. Implement contract first, schema helper/migration separately when necessary, then engine/API/UI with disabled server feature flags and explicit rollback. Keep edits scoped. Prefer proven existing tools/libraries; do not add a model call to classify/rewrite/summarize every turn by default.
5. Run focused tests and the local regression command from README in disposable fictional data. Record actual initial failures and resolve introduced regressions. Do not weaken assertions to make a candidate pass or silently tune the frozen reporting corpus.
6. Exercise user-visible behavior in the running offline app when the slice changes it: separate Owner/Platform Admin, narrow English/Bangla screens, API denial, two shops sharing SKU, stale request and relevant failure/recovery states. If the browser or environment is unavailable, record it as unverified and continue other checks; do not claim visual verification from source inspection.
7. Compare utility and cost before promotion. Update execution status and working-state docs with observed evidence. Continue to the next feasible slice without repeatedly asking for permission for authorized local, reversible steps.

## Evaluation that decides promotion

Follow shared metric definitions. Measure complete supported answers, useful partials, incorrect claims, abstention, unnecessary questions, needless referrals/handoffs, retrieval recall by scope/language, queue-to-terminal p50/p95, model/tool calls and total tokens including auxiliary attempts, repairs and reasoning. Provider cache hit count is not logical token reduction; malformed/missing usage is unknown. Scripted transport timing is not real provider latency or fluency.

Hard gates: zero foreign/private seller facts, wrong exact quotes, unauthorized publication, stale shopping promotion, leaked credentials or unauthorized messages in the named cases. All routine-answer and useful-partial cases must meet their expectations. Candidate behavior must not lose usefulness in a language/intent stratum to improve a global token average. Confirm the targeted miss or waste actually improves. Do not claim universal semantic correctness, production capacity or a savings percentage from narrative specs or synthetic assumptions.

For token reduction, preserve needed price qualifiers, policy exceptions, original SKU/negation/quantities and delivered-choice references. Never truncate a serialized terminal, require English to save Bangla tokens or omit verification to satisfy a token cap. A simpler exact-SKU path can avoid unnecessary retrieval stages while complex requests retain necessary reads.

## Finish, stop and resume

The local milestone is complete only when the implemented S01–S07 scope has executable case evidence, combined regression proof, required schema/grants/restore tests, a visible offline Owner/Platform demo, rollback evidence and synchronized docs. Experimental hybrid/reranking/model changes that fail the improvement gate remain disabled with measured rationale. Mock-channel success is not real-platform activation.

If a check fails, diagnose and fix it within scope. If a tool/service/credential or required coordination is genuinely unavailable, record the exact blocker, attempted remedies and affected gate; proceed with independent authorized work. Do not replace missing evidence with “done.” Stop before destructive user-data operations or an action requiring separate authorization. Prepare the concrete reviewable result first, then explain the specific remaining authorization and why it is required. Do not ask for passwords/keys already available through approved private configuration and never echo them.

When context is compacted or a new session starts, read the execution ledger, inspect actual git/diff state, verify the last recorded result and resume the next pending case/slice. Do not restart the completed work or reset the repository. Preserve any new user constraint over this prompt.

Final delivery: actual branch/base, implemented behavior, files/contracts, real test results and failures, demo start path, measured quality/token/cost comparison, disabled experiments, rollback path and unresolved provider/channel/pilot gates. Keep local implementation, verified local behavior and customer readiness distinct. Never invent a commit, PR, deployment URL, live cache hit or provider result.

Begin with repository inspection, refresh the safe implementation baseline, materialize the S01 control fixtures and S07 baseline measurement, then implement the first verified improvement. Continue through the feasible local sequence.

---

## Short invocation

```text
Read docs/MASTER_IMPLEMENTATION_PROMPT.md in this Plugent checkout and execute its implementation prompt. Preserve current edits and use the S01–S07 specs plus shared gates. Complete authorized offline implementation and verification, record actual progress, and continue through the feasible sequence. Live providers, real customer channels, public exposure, push/merge and deployment require separate authorization.
```
