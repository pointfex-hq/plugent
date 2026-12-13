# Architecture decisions for Phase 2 improvements

[Improvement plan](README.md) · [Steps 01–25](../phase-2-remaining.md) · [Team status](../../docs/team/STATUS.md)

Reviewed against dev at 6d8d154. See the [current architecture](../../docs/team/ARCHITECTURE_OVERVIEW.md) for implemented behavior.

## Decision

Begin with diagnosis in Owner Test Chat. Give one member ownership of 2.5 through a small Super Admin switch and integration rehearsal. Review PR A before committing to B–G. Keep the existing Rails/Vue application, PostgreSQL, Redis, Sidekiq and agent. Real customer traffic stays blocked until the durable conversation and delivery requirements below are met.

The product is a seller assistant for Bangla, Banglish and English. A buyer should be able to correct a size, ask for a total and get an honest delivery answer in one conversation. The model interprets language and proposes approved reads. Rails enforces access, calculates amounts, validates claims and controls accepted history. A stronger model should improve interpretation without changing seller rules. Inherited Rails, Chatwoot and team code can change where evidence justifies it.

## Scope decisions

| Question | Decision and reason |
| --- | --- |
| Move everything to PostgreSQL immediately? | Move spend authority now. Keep disposable preview history for fictional tests with explicit stale-result suppression. Require durable accepted history before live use. Locking only a conversation cannot protect a price changed by an independent writer. |
| Remove the admin page? | Keep a small Super Admin selector because switching without editing configuration is an owner requirement. Move credential entry, draft editing, pricing forms, dashboards and browser probes out of the first release. |
| Add automatic fallback? | Keep it disabled in this path. The current router can fail over quickly on 429/503. Ensure the new profile path selects just one route and cannot inherit a legacy fallback. |
| Adopt the reviewers’ prices, quotas and cache savings? | No. Measure the approved account and model. Assume no caching benefit in capacity planning. Compare stable prompt prefixes and smaller tool results experimentally. No fixed reasoning parameter across incompatible adapters. |
| Replace all evaluation gates with one set? | Start with about 50 high-risk scripted development cases including 20 outage cases. Preserve separate independent reviews and formal gates. No 230-case prerequisite or new photo collection. |
| Are all predicted incidents observed? | No. Quota failures and the HTTP 400 are documented. Worker loss, stale commits, duplicate billing and private disclosures are risks to test. Defer fair scheduling, a second rewriting model and broad local language parsing. |

## Source checks and their limits

Paths relative to PlugentBrain/app. These are source observations, not results of a new runtime test.

- javascript/dashboard/routes/dashboard/plugent/TestChat.vue checks pending before send. That protects one UI instance. Test another tab and direct API requests.
- services/plugent/assistant/agent/session_context.rb tracks selected_item and selected_variant and clears some invalid selections. conversation_memory.rb sets a 30-minute TTL. Retain that default. Check renewal, explicit resets and corrections. Never let an expired product reference silently resolve to an unrelated item.
- services/plugent/assistant/provider_adapter.rb records HTTP status, handles 429 and raises provider_unavailable for other unsuccessful responses before success-body parsing. The observed 400 needs a safe subcode. A malformed tool payload is one hypothesis.
- services/plugent/assistant/preview_turn_scripts.rb already claims queued work and converts overdue turns to failed during reads. Claim clears submitted text and photo from stored state. A worker dying after claim cannot be assumed replayable. Preserve the timeout path. Do not add a second competing retry mechanism.
- preview_turns.rb can commit memory and result together in Redis. PostgreSQL fact changes are outside that operation. reply_budget.rb presently uses Redis and micro-BDT. provider_config.rb supports Groq, Gemini and OpenAI-compatible adapters.
- controllers/super_admin/application_controller.rb authenticates platform admins. Keep Plugent settings separate from restart-dependent Captain settings in models/installation_config.rb.

## Minimal administrator experience

~~~text
AI Engine • all Owner Test Chats
Active   Economy / configured model / revision 1
Choose   [ Approved profile and exact model ▼ ]
Scope    Fictional data only     Limits    Read-only
[ Activate ]   [ Restore previous ]   [ Pause external calls ]
~~~

Economy, Balanced and Premium are optional names. Show only configured profiles. Start with one. An operator provisions an approved endpoint, exact model, server secret reference, permissions, tested capabilities, rates and caps. A new secret may require deployment. A provider with a different protocol may require an adapter. Switching between already provisioned, verified profiles needs neither code edits nor a restart. Purchasing API access remains separate.

Use a short pause while active turns finish or expire. This avoids maintaining multiple live credential versions for old jobs. Show progress, enforce a timeout and make failure visible. Do not silently lose a queued message. Activation changes future turns across preview shops, including existing sessions. Preserve validated facts and references only within their authorized scope. A destination change never grants permission to forward earlier chat. The same model can perform differently after a vendor revision. A successful switch proves routing only.
