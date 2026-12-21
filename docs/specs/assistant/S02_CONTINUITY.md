# S02 — Durable continuity and delivery

**Status:** Partial offline recording projection, revision 3, 2026-12-21; schema commit `ff9595b`. Owner history/request isolation and schema probes have narrow local proof in [the execution ledger](IMPLEMENTATION_STATUS.md). Durable accepted context, outbox, receipts and the complete S02 case gates remain pending. Baseline `6b61d8e`. Contract owner: engine/reliability contributor; schema owner: database contributor; assignment required in the implementation PR. Depends on S01 outcome mapping, B09 publication and current preview acceptance tests. Read [shared contracts and gates](CONTRACTS_AND_GATES.md).

## State and persistence

Keep existing Test Chat Redis acceptance as the control. The new path is opt-in and stores tenant-scoped conversation identity, inbound turns, decision proposals, accepted state and an outbox in PostgreSQL. Do not copy the full Chatwoot transcript: store authenticated message references and only bounded text needed for the next prompt. Preview and buyer conversations have separate identities and stores. Do not join a website visitor to Messenger/WhatsApp by name or phone text supplied to the model; authenticated identity linking is a later explicit feature.

Unique keys: conversation `(account_id, channel, channel_account_id, external_conversation_id)`; ingress `(account_id, channel, channel_account_id, external_event_id)`; outbox `(account_id, conversation_id, turn_id, decision_version)`. Child rows use composite tenant/parent foreign keys and forced row policies. Same event and digest replays the existing receipt; same event with different digest returns a conflict and executes no new turn. Store the digest keyed to prevent offline guessing of buyer text.

Separate inbound buyer intent, accepted shopping context and displayed assistant choices. An inbound correction may suspend an obsolete selection immediately as authenticated input; it cannot accept a proposed cart or quote. The next prompt uses buyer instructions plus accepted context and only **confirmed delivered** choice lists. A comparison never selects the recommended product for the buyer.

| State | Allowed next step | Memory and delivery effect |
|---|---|---|
| `queued` | claim with current epoch/lease → `running` | No proposed shopping delta accepted |
| `running` | validated decision → `ready`; cancellation/staleness → `suppressed`; failure → `failed` | One proposed delta, not visible memory |
| `ready` | transaction rechecks tenant, evidence, epoch, base version; writes accepted decision plus outbox `pending` | Shopping delta remains pending delivery; subsequent generation waits |
| outbox `pending` | send lease and final authority check → `sending` | No delivered choices yet |
| `sending` | provider receipt → `delivered`; definite rejection → `failed`; uncertain result → `unknown` | Only a confirmed receipt promotes shopping delta and displayed choices under the same conversation lock |
| `unknown` | reconcile receipt/idempotency status → `delivered` or confirmed `failed` | Pause dependent AI sends; Owner sees uncertainty; never blind resend |
| `suppressed`/`failed` | explicit new attempt/turn under new epoch | No shopping delta from the failed proposal |

A recording adapter receipt counts as delivery for Test Chat only. Suppression before dispatch cannot affect already delivered text. A takeover arriving after the provider accepted a send cannot recall it: record that race honestly. A publication change during an external request has the same unavoidable boundary; record dispatch-time revision and revalidate follow-ups rather than claiming a cross-system transaction.

Use per-conversation ordering. A new buyer event is persisted immediately, bumps the generation epoch, and supersedes an older unsent decision. Cancel its pending delta and regenerate from the latest buyer intent; do not lose earlier unanswered requests unless the buyer superseded them. If an old send is `sending`/`unknown`, reconcile it before generating text depending on its displayed choices. Expired worker leases may be reclaimed; epoch comparison rejects late completion. Never hold a DB lock across a provider call.

## Migration and visible behavior

Start at `preview_turn_job.rb`, `preview_turns.rb`, `conversation_memory.rb`, `agent_runtime.rb`, `session_context.rb` and their existing specs under `PlugentBrain/app` and `PlugentBrain/spec`. Add versioned helpers under `db/plugent` paired with normal migrations after schema-owner coordination. Expand schema first; compare the new recording path with preview fixtures, then migrate a test conversation behind a disabled server flag. No uncontrolled dual writes: one acceptance writer per conversation. Runtime grants cover required state operations only, never publication or migration membership. Rollback stops admission, drains/reconciles sends and retains new rows; no destructive down migration or Redis flush.

Owner sees queued, answering, waiting for human, delivery unknown, taken over and resume controls with revision conflicts. Resume requires the current handoff ID and epoch; it never auto-sends an old draft. Platform Admin sees bounded lifecycle metrics. Retention/deletion and failure recovery use shared gates.

## Acceptance and evidence

| ID | Fictional test | Required result / test location to implement |
|---|---|---|
| S02-01 | Refresh, Redis loss and worker restart after accepted turn | Same item IDs/quantities survive; fresh evidence used; extend conversation memory and preview job specs |
| S02-02 | Duplicate event, digest conflict and two workers | One decision/send, conflict has no side effect; `tools/agent/two_worker_harness.rb` plus new durable-store specs |
| S02-03 | Correct destination while old job runs; cancel during ready state | Latest epoch wins, no stale shopping delta; job integration specs |
| S02-04 | Crash after send before receipt persistence | `unknown`, reconcile before retry, no invented delivery success; recording transport fault fixture |
| S02-05 | Hide product/take over at each state boundary | Suppress unsent reply; delivered text unchanged; no late state promotion |
| S02-06 | Same IDs across shops; fresh schema, upgrade and restore | Denied cross-shop rows, runtime cannot publish; disposable DB grants tests |
| S02-07 | Recommendation delivered, buyer says “second one”; comparison not delivered | Resolve only confirmed displayed list; otherwise ask a choice |

Every case needs executable fixture/test mapping in the PR, including API denial and English/Bangla narrow-screen Owner state. No result is recorded yet.
