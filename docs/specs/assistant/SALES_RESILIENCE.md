# Sales-aware failure handling and human handoff

**Status:** Partial offline implementation, revision 2, 2026-12-21. Continuing purpose: integrate the supplied sales-resilience prompt with S01–S07 and record the boundaries still requiring implementation. This document is not a production-readiness declaration. See [actual execution](IMPLEMENTATION_STATUS.md) and the [shared gates](CONTRACTS_AND_GATES.md).

## Implemented boundary

`FailureFallback` classifies explicit buyer wording into purchase, price, availability, delivery, comparison, support or general. Unknown and negated purchase intent use a neutral response. English, Bangla and Banglish are covered by the versioned [fictional corpus](../../../tools/agent/assistant_failure_cases.json). Existing emergency, human-request, complaint and payment-proof checks run first. Classification makes no model call and cannot authorize a shop fact, cart update, order or human task.

The orchestrator first attempts its existing current-evidence/quote recovery. If that fails, `PLUGENT_SALES_AWARE_FALLBACK=true` enables intent-specific temporary retry wording. This flag defaults off. The original protected retry remains the rollback control. Existing provider routing, circuit, reservation and retry bounds remain authoritative; this feature adds no retry or dependent provider call.

The supplied sample acknowledgements include “we received your question” and a future response promise. Those are unsuitable before durable inquiry capture succeeds. Current replies therefore acknowledge interest or the topic, explain the temporary inability to verify, and suggest retrying. They do not claim persistence, notification, stock, price, an SLA or a completed handoff. A repeated request ID retains existing preview idempotency. There is no claim that separately submitted new IDs receive conversation-level fallback deduplication.

Provider failure, unresolved business facts and buyer intent remain separate. Provider errors have fixed diagnostic categories. A timeout alone does not create an Owner correction task or waiting state. A supported quote remains an answer. A genuine unresolved seller topic uses the existing `KnowledgeGapCapture`; a buyer handoff uses the existing preview waiting/resume controls. An unanswered turn is not proof that a seller fact is absent.

## Continuity across buyer messages

The development [sales journey manifest](../../../tools/agent/sales_conversation_cases.json) maps eleven conversations and 48 buyer messages to executable authenticated request tests. Each conversation keeps one signed preview session. The provider is scripted; publication, tools, calculator, job acceptance and Redis memory are real isolated components. These tests establish state and evidence behavior, not live model fluency.

Winning answers save the displayed product order separately from undisplayed search candidates. Ordinal follow-ups use only that displayed order. Quotes bind the buyer's subject, requested variant, explicit or previously accepted quantity and one resolved destination. An explicit add-on preserves every existing cart line; changing a line cannot substitute a different published variant. Competing delivery areas remain unresolved while a verified subtotal can still be useful. An accepted budget may constrain a subsequent recommendation; an item-price fit does not establish a whole-order budget including delivery.

A completed uncertainty or temporary retry can retain one explicit new buyer SKU as **unverified intent**. It suspends obsolete active references and preserves the prior accepted lines in `suspended_cart`; it never installs a model-proposed replacement cart. An outage without an explicit new subject leaves the accepted cart unchanged. Cancelled, interrupted, superseded, stale and unauthorized turns cannot accept this change. A later short follow-up must read the pending SKU afresh; it cannot fall back to the old product. A verified new cart replaces the suspended reference only after normal acceptance. No automatic restoration or combination is allowed.

These are bounded current-preview improvements. Memory still expires with Redis and uses the existing 12-message history. Unknown arbitrary wording can require clarification. Delivery eligibility remains limited to published rules and configured zones. This is not durable cross-session cart recovery, a universal language resolver or an order-placement feature.

## Recording and privacy

`PLUGENT_DURABLE_PREVIEW_RECORDING=true` enables a PostgreSQL projection of winning Owner Test Chat turns. The isolated `ops/local` profile enables it; application code defaults off elsewhere. `plugent.preview_transcript_turns` stores authenticated account/Owner identity, turn/session identity, sequence, admitted message, bounded result fields and policy revision. Unique turn identity prevents duplicate projection rows. Runtime receives SELECT/INSERT and sequence usage, without UPDATE/DELETE, publisher or migrator membership. Forced RLS requires the current active shop and current Owner; foreign shops and different Owners cannot read the projection.

Recording occurs after Redis acceptance and outside the read-only evidence transaction. Failure is logged by fixed event and error class, with no buyer SQL binds. It does not fabricate a saved-inquiry acknowledgement. History GET sends `private, no-store` and rechecks current policy and evidence before returning seller claims. Saved previews are labelled as history. They cannot resume an old handoff or replace an active new reply when a late history request arrives.

This projection stores the **admitted preview message**, not a complete immutable original inbound transport event. It is not a persistent accepted cart, an external delivery receipt, a human inquiry lifecycle or an outbox. A crash between Redis acceptance and projection can omit a row. Reset clears the active preview; saved rows are retained and can appear after refresh. Account/Owner deletion cascades through the foreign keys. A scheduled retention policy, export/deletion workflow and restore tombstones remain open S02/OPS work.

## Notifications and integrations

The repository has Chatwoot notifications (`app/builders/notification_builder.rb`, `app/models/notification_setting.rb`, agent/administrator notification mailers) and buyer WhatsApp transport (`app/models/channel/whatsapp.rb`). None is evidence of a configured Owner-inquiry WhatsApp delivery workflow. The preview has no authenticated real buyer/channel identity to reuse for such a send. No new external alert or guessed recipient has been attached to these paths.

Persistent inquiries with NEW/ACKNOWLEDGED/IN_PROGRESS/REPLIED/RESOLVED, independent dashboard/email/WhatsApp outbox receipts, bounded notification retries, owner replies with human attribution and conversation takeover remain **unimplemented**. The intended integration belongs to S02/S06 and must preserve inquiry persistence even when all notification channels fail. Missing channel configuration must remain unconfigured, never delivered. Live API/provider/channel tests require separate authorization under the master prompt.

## Prompt requirements mapped to current proof

| Supplied phase / cases | Current result and remaining gate |
|---|---|
| Phase 0: source inspection | Provider/router, persistence, catalogue/publication, Owner preview, notification models and isolation inspected. Graphify ran local code-only AST extraction; no semantic API call. |
| Phase 1; cases 1–7 | Existing provider classification/router contract retained. Timeout, quota, unavailable, auth and malformed failures have new orchestrator fallback coverage. Empty/malformed provider envelope cases remain covered by existing adapter tests; no live recovery claimed. |
| Phase 2; cases 8–14 | 27 multilingual intent fixtures and 15 failure/language orchestrator cases. Complaint safety precedence is included in the paired scripted measurement. Ambiguous intent remains general. No new provider call. |
| Phase 3; cases 15–20 | Winning preview projection, duplicate projection, minimized/suppressed exclusion and history API are tested. Durable buyer ingress, exact original event capture, inquiry product/variant context, persistence-failure acknowledgement and inquiry lifecycle remain open. |
| Phases 4–5; cases 21–28 | Owner Test Chat history is accessible. This is not an inquiry dashboard or notification outbox. WhatsApp/email success, independent failure, retry and notification deduplication are unimplemented. |
| Phase 6; cases 29–33 | Existing Redis accepted-turn, replay, stale/cancel/tenant tests remain mandatory. Saved preview refresh is tested. Redis-loss continuity, durable concurrent workers and human reply association remain open S02/S06 gates. |
| Phases 7–8; cases 34–36 | Current source/quote/publication/tenant fences retained. Unknown aggregate token usage survives failed auxiliary router attempts. Cached token bounds remain tested. Request-contract byte counters include repeated attempts, with no prose in counters. Bytes are not tokens or provider latency. |
| Phases 9–11 | Commands, failures and actual results are in the execution ledger. Full S01–S07/OPS, build/browser, notification and readiness gates must be reported separately. |

## Local operations

Use the README offline startup. Apply ordinary Rails migrations with the migrator, then the checked-in runtime grants as the launcher does. Rebuild after interface changes. Recording schema rollback is deliberately irreversible; disable recording and keep data instead of dropping history.

Run `node scripts/local.cjs test` for the combined disposable suite. The scripts `tools/agent/failure_measure.rb` and `tools/agent/preview_transcript_schema_probe.rb` run with Rails loaded inside an isolated fictional stack. The schema probe additionally requires `RAILS_ENV=test` and `PLUGENT_DISPOSABLE_STACK=1`; it creates and removes only randomly named disposable probe databases and its own test role. It does not restore the application's database. Its minimal parent-schema proof complements the full schema-load, migration and publication-grant suite.

`PLUGENT_FULL_KNOWLEDGE_READS=true` separately permits `search_shop_knowledge(full_body: true, limit: 1)`. It preserves the existing authorized dispatcher and finite tool/time/byte limits. Oversized full records return an explicit size error; no clipped body becomes complete evidence. This is partial S03 source access, not cursor pagination or a complete-policy guarantee. Disable the flag to roll back. No embedding, external messaging or response cache is enabled by any of these flags.
