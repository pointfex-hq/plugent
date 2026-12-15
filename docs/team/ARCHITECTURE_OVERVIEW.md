# Plugent architecture

The [v4 design decisions](../../plan/phase-2-improvements/architecture-decisions.md) cover planned PostgreSQL spend accounting, runtime profile switching and the separate live delivery requirements. The preview path below describes current behavior.

## Current Owner Test Chat path

[Delivery status](STATUS.md#start-here) · [Proposed changes](../../plan/phase-2-remaining.md) · [Implementation evidence](PHASE_2_QUALITY_CHECKS.md)

1. Vue submits a scoped request to the [Rails controller](../../PlugentBrain/app/controllers/api/v1/accounts/plugent/test_chat_controller.rb). `PreviewTurns` + `PreviewTurnAdmission` enforce single-active-turn locking (`409 preview_turn_busy`), idempotent replay, and explicit text replacements (`PreviewReplacement`) in Redis while pinning the active `LlmControlStore` generation.
2. [PreviewTurnJob](../../PlugentBrain/app/jobs/plugent/preview_turn_job.rb) claims the turn, checks owner access and `PreviewPolicy`, enforces `ConversationState#waiting_reason` and `ReplyBudget#rate`, and routes text through `AgentRuntime` (or `OfflineResponder` during outages/pauses). Staff waiting and safety rules (`SafetyPolicy`) take precedence over selling.
3. The provider router (`ProviderRouter.for_agent`) builds a single-route adapter (`allow_fallback: false`) from `LlmRuntimeControlService` / `LlmProfileRegistry` or env configuration. Durable PostgreSQL spend authority (`SpendLedger`, `SpendLedgerWindows`) locks `platform -> shop` windows in micro-BDT (`Asia/Dhaka`), `ProviderRateLimiter` enforces Redis RPM/TPM and cooldowns, and `AttemptReconciler` (`ReconcileLlmAttemptsJob`) settles stranded pre/post-dispatch attempts. Five allowlisted read-only tools (`search_catalogue`, `get_product_details`, `search_shop_knowledge`, `get_delivery_fee`, `calculate_quote`) run under `AssistantContext.for_owner_preview` with forced PostgreSQL RLS.
4. Rails validates grounded/summary/clarify/objection plans (`TerminalPlan`, `TurnEvidence`, `ReplyRealizer`, `QuoteReply`) and rechecks live PostgreSQL revisions (`EvidenceRechecker`) before atomic Redis completion (`COMPLETE_AND_COMMIT`). Owner-only missing topics are recorded best-effort in `plugent.knowledge_gaps` (`KnowledgeGapCapture`), and presentation revalidates policy revision, waiting state, and live PostgreSQL evidence revisions on every `GET` and replay.
5. Optional photos use the local encoder and pgvector (`PhotoMatches`). For Phase 2.7 text-only acceptance (`Q3`), photo matching is explicitly disabled while preserving existing code and 7-day deletion obligations.

Earlier interpreter and single-call constraints below describe the original response path. Use the agent sections for the current text loop. Preview does not deliver customer messages or create orders.

Use this page for the current architecture and shared boundaries. [Team status](STATUS.md) records verification, the [runbook](HOW_TO_RUN.md) gives operating commands, and [open issues](OPEN_ISSUES.md#next-tickets-in-dependency-order) points to the [Phase 2.2 specification](PHASE_2_2_AGENTIC_CONVERSATIONS.md). The [Main SRS](<../../plan/Plugent Main SRS by Team Pointfex.md>) is a draft product reference. Verify implementation against the merged source.

## Modular monolith

Keep one Rails application with the existing Vue workspace, PostgreSQL, and Sidekiq. The local Python encoder is an internal compute worker. It has no authority to read shop records or send customer messages.

| Boundary | Responsibility |
| --- | --- |
| Owner preview | Authorize the dashboard owner, bind the signed preview session, queue and poll turns, and recheck policy before presentation. A future live-channel adapter will supply its own trusted identity and delivery boundary. |
| Assistant | Apply safety and usage checks. Let the model choose approved reads and interpret their results inside a bounded loop. Phase 2.2 adds validation and rendering that ties business claims to the records actually used. |
| Catalogue and business data | Own account-scoped products, variants, stock, photos, aliases, published knowledge, and delivery settings. Owner writes use `ShopContext`. Assistant reads use `AssistantContext` and PostgreSQL row-level security. |
| Future transactions | Orders, bookings, payments, and courier actions are outside the current assistant surface. A future transaction workflow needs server-owned authorization, confirmation and idempotency. |
| Encoder worker | Normalize and embed approved catalogue images and temporary query images. Return bounded numeric vectors and version metadata. Rails decides eligibility, ranking policy, card contents, and retention. |

Owner preview calls the agent for text and the existing photo-match path for photos. It uses its own result store and can simulate a waiting-for-human outcome. [Preview contract](../P2-01_TEST_CHAT_CONTRACT.md) · [Future channel handoff](../../plan/03-meta-inbox-handoff.md) · [Future orders](../../plan/04-orders-pilot.md)

## Code and shop data

| Keep in code | Read as data |
| --- | --- |
| Tenant and role checks, safety priority, takeover and resume transitions, allowable actions, explicit confirmation, idempotency, and unknown-data fallbacks | The shop’s prices, inventory and variants, delivery zones and fees, hours, approved policies, product aliases, and active knowledge |
| Validation of action arguments, source freshness, response limits, and eligibility for photo cards and purchases | Owner-managed capabilities, language and tone preferences, and published shop settings with revisions |
| Provider schemas, adapters, deadlines, and fallbacks | Approved deployment choices and versioned per-shop rollout settings. Keep credentials in private runtime configuration. |

Use the same read tools across shop types. Published shop records can supply facts. Seller instructions, uploaded content, and customer text are inputs and cannot grant capabilities.

## Interpreter contract

The historical T1 path uses `Interpreter.call(message:, context:)` and `GroundedReply` for typed, deterministic reads. The current Owner Test Chat text path uses `AgentRuntime` and the model selects tools. Some interpreter language detection and safety rules are shared. The legacy text pipeline and photo behavior have separate regression coverage. [Historical T1 evidence](STATUS.md#phase-2-t1-sign-off)

## Phase 2 answer-quality follow-up

### Catalogue CSV mapping

The Owner imports items through the account-scoped catalogue preview and confirmation endpoints. A seller file can supply explicit header mappings for the selected template. Rails runs mapped and exact-template uploads through the same row and SKU validation, and the owner reviews the server-staged item values before confirmation. PostgreSQL owns the preview, item writes and replay receipt. [CSV contract](../../plan/10-phase-1-system-design.md#phase-23-seller-csv-column-mapping)

### Owner knowledge intake

Owners can paste or dictate notes alongside the existing forms and import workflow. Rails splits notes into candidates before any provider call and keeps sensitive clauses out of that request. The provider classifies one row per original item. Rails validates the correspondence and requested metadata, retries once on invalid output, and still returns separate drafts when the provider is unavailable or disabled. Approval remains explicit. The review screen displays original excerpts, highlights numbers and dates, identifies private notes and checks conflicting amounts against the current catalogue. Timed offers require expiry. Published entries can carry shop-scoped search aliases. [Two-width browser evidence](../../plan/evidence/phase2-answer-quality/knowledge-intake-browser/README.md)

The Owner reviews each suggestion beside its source excerpt and chooses **Publish for assistant replies**, **Save privately**, **Save as inactive**, or discard. Suggestions stay in the current screen and make no knowledge writes. The reviewed create request sends an explicit decision and the final entry fields. A shop switch discards pending proposals. The original excerpt and review flags are transient.

### Publication and retrieval

Keep knowledge drafts separate from published entries. Exclude private, unpublished, expired, and wrong-shop entries before building any customer-answer context. The owner API derives a publication status from the saved flags and expiry. Active, public, unexpired entries are eligible within their recorded scope. Resolve applicable shop-wide, category, and product notes under the current shop, including explicit product exceptions. Current shop records supply price, stock, variants, and fees. Published knowledge supplies approved shop policies and explanations.

Catalogue and knowledge tools rank bounded candidates in Rails. `SearchCatalogue` reads up to 200 candidates before ranking, and `SearchShopKnowledge` reads up to 100 published candidates before applying product/category relevance. `GetProductDetails` reads 20 variants while the owner API permits 50. Phase 2.3 should narrow candidates in PostgreSQL before applying the cap, preserve indexed exact SKU lookup, and measure recall with Bangla, Banglish, English and alias fixtures.

### Natural, grounded replies

Plugent is an agentic conversational assistant. The model can answer directly, retrieve, use several read tools, or ask for clarification. Safe, low-risk general questions, including unrelated questions and opinions, can receive natural replies without shop tools or a shop-related redirection.

The 2.1 agent accepts final provider text and aggregates sources from the turn. In the proposed 2.2 design, Rails validates current-turn typed evidence against tenant, record identity, revision, field and value type. Rails renders authoritative seller claims from validated values. Free-form text is available for admitted general replies and cannot supply seller prices, availability, fees, discounts or commitments. Unsupported seller claims lead to clarification or fallback. Recommendations must use recorded attributes.

The owner-approved defaults are customer-facing availability with internal stock counts kept private, unknown stock preserved as unknown, and clarification or owner confirmation for unresolved policy conflicts. General product knowledge stays visibly separate from facts about a seller's products. Deterministic safety and escalation decisions remain in the application. [Phase 2.2 issue specifications and acceptance cases](PHASE_2_2_AGENTIC_CONVERSATIONS.md)

### Provider reliability

The legacy `model_written_replies` preference governs legacy wording and draft paths. Owner Test Chat text checks the effective assistant enable policy and the agent runtime checks provider readiness. It does not use that legacy preference as an agent switch. Provider selection, rates, credentials and limits are server-side. The owner verifies quota, billing and data controls before approving a real-data pilot. [Provider setup](HOW_TO_RUN.md#phase-21-agentic-test-chat--verification)

### Acceptance and rollout

Keep historical comparison results and holdout sets tied to their respective baselines. The [2.2 acceptance issue](PHASE_2_2_AGENTIC_CONVERSATIONS.md#p22-04--verify-the-integrated-conversational-mvp) defines the synthetic Groq review and owner-approved gate. Record reviewer results separately for English, Bangla, Banglish, and mixed-language conversations. The owner approves any real-data or production rollout.

## Feature settings and provider replacement

Test Chat reads the versioned shop policy before work and before presenting results. The Owner controls photo matching through `assistant_channel_overrides.test_chat.photo_matching`. Preview photos require the local encoder and volatile photo store. Set `PLUGENT_TEST_CHAT_DISABLED=true` in Rails and Sidekiq to suppress previews even when shop policy allows them. Recreate both processes with the flag unset to restore previews. Ordinary text agent turns return a safe provider-unconfigured fallback when no provider is available.

Live-send and durable staff-takeover policy are future channel requirements. In Owner Test Chat, the browser toggle edits the global assistant flag. The composer uses the effective policy returned by settings, including the channel override and server switch. Completed retries and polls recheck eligibility and refresh photo matches. See the [owner walkthrough](TEST_CHAT.md#check-effective-preview-controls).

Authorize changes through the Owner settings API, audit the revision, and resolve effective settings before work. Re-read the latest settings and conversation mode immediately before presenting a preview or sending. A queued job must not override an intervening switch-off or staff takeover. Re-enabling a feature applies to new eligible turns. An old queued result does not become eligible again.

Use a shared contract for any alternate interpreter or photo encoder. Contract tests cover accepted input, schema and vector validation, version and dimensions, timeout and quota behavior, and deterministic fallback. Keep local adapters as the baseline. A new encoder gets its own index generation keyed by shop, model and preprocessing version, dimensions, and the source image digest. Build and verify that generation beside the old one. Never compare vectors from different embedding spaces or reuse old thresholds without measurement.

Run eligible shadow evaluations without sending a second reply or changing the conversation. Use synthetic or specifically approved inputs, including provider and retention approval for any production media. Compare accuracy, false acceptance, latency, memory, and cost against the active adapter. Activate for one authorized pilot shop only after passing the same acceptance checks. Roll back the shop’s adapter and active index generation together, and leave the working baseline available.

## Customer experience acceptance

| Rule | Observable exit test |
| --- | --- |
| Answer verified parts together | A variant and delivery question produces one reply with the known facts and at most one unresolved question. A confirmed product or area is reused until the buyer changes it. |
| Keep clarification short | An ambiguous photo asks which item the buyer means. A repeated unresolved question in the same context offers staff or a specific alternative, with no second identical question. A buyer correction resets that question. |
| Keep suggestions honest | A lookalike is labelled as similar. An absent, hidden, removed, or foreign item cannot be offered. Unknown stock can appear as unknown; a purchase action requires a currently eligible variant with verified availability. |
| Send once and respect staff | Duplicate delivery and bursts of related attachments produce one appropriate reply for the logical turn. A new staff takeover or disable before send suppresses the queued AI reply. |
| Degrade without stalling | A provider timeout, quota error, or expired photo yields one timely grounded fallback, a name/SKU prompt, or a staff option. No repeated progress messages or promises of a staff check until the handoff is recorded. |
| Keep language and context | Fresh tests cover Bangla, Banglish, English, and mixed requests, corrections, messages split across turns, and service shops. Safety and payment paths still take precedence. |

## Phase 2.1 agentic foundation (Owner Test Chat)

Owner Test Chat text turns now run through the shared, reusable `Plugent::Assistant::AgentRuntime` (`Agent::Orchestrator`, `Agent::ToolRegistry`, `Agent::Limits`, `Agent::SafetyPolicy`, `ConversationMemory`, and `ShopPersona`) instead of regex/template routing:

- **Trusted non-admin runtime context (`Plugent::AssistantContext`):** Owner Test Chat verifies active administrator membership via `ShopContext` without impersonating an administrator during tool reads. Tool queries run inside `SET TRANSACTION READ ONLY` with `plugent.runtime_role = 'assistant'`, blank `plugent.actor_id`, and `plugent.account_id`. PostgreSQL `assistant_read` `FOR SELECT` RLS policies enforce single-tenant active non-deleting accounts, `status = 'visible'` catalogue items/variants/images, and active public unexpired knowledge entries, while denying `import_previews`, `setup_profiles`, and all writes.
- **Provider-neutral tool-calling contract (`ProviderContract`, `ProviderConfig`, `ProviderRouter.for_agent`):** Groq, supported Gemini Flash models, and OpenAI-compatible endpoints use server-side configuration. Each outbound attempt must reserve estimated spend in the shop's daily Redis counter, including on failover. The owner-facing usage endpoint reads that counter. [Provider setup and rates](HOW_TO_RUN.md#phase-21-agentic-test-chat--verification)
- **Allowlisted read-only tools (`Tools::BusinessTools`):** `search_catalogue`, `get_product_details`, `search_shop_knowledge`, and `get_delivery_fee`. Arguments are strictly schema-validated; tenant IDs are forbidden in tool schemas and always injected from trusted server context. No write-capable business tools (orders, stock decrement, payments, courier booking, refunds) exist in Phase 2.1.
- **Conversation context & persona:** Bounded per-session Redis history (`ConversationMemory`, 30-minute TTL, account + SHA-256 session-scoped) and `ShopPersona` (shop name, tone, default language, and delimited owner instructions).
- **Owner Test Chat integration:** `PreviewTurnJob` routes text turns through `AgentRuntime`, keeps `PhotoMatches` independent for photo turns, and exposes a minimal owner-only observable execution trace in `TestChat.vue`. The Test Chat assistant toggle reads and persists `business_settings.assistant_enabled` via `/settings`. Live Meta channels remain out of scope for Phase 2.1.

## Phase 2.2–2.4 ownership and integration

### Phase 2.2 · Grounded agentic selling conversations · Member A

Deliver a text preview that uses verified shop facts, follows corrections, and recommends or compares a small set of products in the buyer's language. Reach a working MVP against the current read tools and a controlled catalogue. A owns the agent/runtime, reply validation, and conversation payload. The [Phase 2.2 specification](PHASE_2_2_AGENTIC_CONVERSATIONS.md) is the issue source. A makes the minimal accepted-history integration with Member C reviewing.

#### Phase 2.2 implemented architecture (#16–#19)

On an authenticated text turn, `PreviewTurnJob` obtains the owner-preview context and calls `AgentRuntime` with `persist: false` and the turn's `policy_revision`. `Orchestrator` runs deterministic `SafetyPolicy` checks before model spend, then executes one bounded loop using the existing provider router, Redis daily spend reservation, round, time, and tool limits. Groq remains configurable through `PLUGENT_LLM_PROVIDER`, `PLUGENT_GROQ_MODEL` (tested with `openai/gpt-oss-20b`), and server-side `GROQ_API_KEY`. Scripted tests require only PostgreSQL and Redis. [Provider settings](HOW_TO_RUN.md#phase-21-agentic-test-chat--verification)

- **Terminal reply admission (`Agent::TerminalPlan`, `Agent::GeneralAnswer`, `Agent::DirectReplyBoundary` — #16):** Admits four modes (`direct`, `grounded`, `clarify`, `unavailable`) via plain-text directives (`DIRECT:`, `GROUNDED:`, `CLARIFY:`, `UNAVAILABLE`) or strict JSON. Prompting plain-text directives prevents Groq `openai/gpt-oss-20b` from routing JSON output into its hidden Harmony commentary channel when tools are enabled. `GeneralAnswer` admits greetings, casual chat, safe general knowledge, general product advice, and harmless unrelated questions across English, Bangla, Banglish, and mixed languages with zero tool calls and empty sources. `DirectReplyBoundary` enforces compositional semantic-frame rules across both `DIRECT:` and JSON `mode: "direct"` formats so model prose cannot independently establish prices, fees, discounts, availability/sizing, shop policies, fulfillment timelines, or commitments even when paraphrased. Grounded plans accept up to six current-turn typed evidence handles or claim descriptors spanning at most three distinct `catalogue_item` records, with zero free-form prose.
- **Scoped evidence and variant normalization (`Agent::TurnEvidence`, `Agent::VariantMatcher` — #16, #18):** Converts successful results from the four existing read-only tools into turn-local typed handles (`kind:record_kind:id:r<rev>[:item<id>:r<rev>]:<nonce>`), verifying shop ownership (`account_id`), record identity, revision, permitted field and value type, and variant-to-parent identity (`catalogue_item_id`). `VariantMatcher` normalizes both `color` and `colour` (plus `size`, informal spellings, and mixed-script SKUs such as `PNJ-204-এর black L`), rejects conflicting `color`/`colour` values, and withholds mismatched variants or base-item prices so evidence for one variant cannot be served for another. `SearchShopKnowledge` flags ambiguous multi-match and truncated bodies so partial or competing policies cannot be cited as authoritative.
- **Accepted session context, freshness recheck, and atomic Redis commit (`Agent::SessionContext`, `Agent::EvidenceRechecker`, `ConversationMemory`, `PreviewTurns`, `PreviewTurnJob` — #17):** `ConversationMemory` stores bounded history (12 messages, 1,500 chars/entry, 30-minute TTL) alongside a versioned `SessionContext` (`selected_item`, `selected_variant`, up to 3 `candidate_items`, `pending_clarification`, `language`, `policy_revision` — never prices or fees). Before accepting a grounded answer, `EvidenceRechecker` runs a bounded tenant-scoped read under RLS checking revisions, visibility, variant parent visibility, and knowledge `published_for_reply` expiry; mid-turn edits return `safe_fallback` (`stale_evidence`) without restarting the provider loop. `PreviewTurnJob` reloads `PreviewPolicy`, passes the resolved integer `policy_revision`, and commits turn completion + history + context in one atomic Redis Lua operation (`COMPLETE_AND_COMMIT`), rejecting cancelled, suppressed, duplicate, and stale concurrent completions (`stale_context`). Revision-aware reads exclude legacy untagged history and prior-policy entries while preserving revision-less callers before transition; on the first revision-tagged commit or any policy-revision change (`next_policy ~= nil and prev_policy ~= next_policy`), Redis atomically purges (`DEL`) the prior history list before appending so legacy or earlier-policy messages never reappear.
- **Grounded multilingual recommendations and comparisons (`Agent::RecommendationEvaluator`, `Agent::SessionContext` — #18):** Evaluates explicit budget caps across plain, comma-formatted, Bengali-digit, Banglish suffixes such as `1500 takar moddhe`, and `k`-shorthand inputs (`under 1500`, `under 1,500`, `under ১,৫০০`, `under 1.5k BDT`), variant-specific prices when a variant is requested, fixed pricing, and confirmed `in_stock` status as hard constraints so quote-only, unknown-stock, out-of-stock, and over-budget items cannot qualify as proven fits. Ambiguous or unparseable stated caps (e.g., `under 1.5k-2k BDT`, `under 1,50 BDT`, `under fifteen hundred`) set `budget_unclear?` instead of falling back to unlimited and trigger `CLARIFY: budget` (`clarify_budget`) before recommending. Supports `price_comparison` across up to 3 verified candidates preserving currency, material, and stock distinctions plus an explicit seller-reason-unavailable note when comparing prices without a recorded explanation, adds `CLARIFY: preference` for underspecified gift queries, carries established language across terse Banglish follow-ups (`dam?`, `black ta?`, `L ache?`), and honors explicit English/Bangla/Banglish switches.

#### Phase 2.3 handoff

- **Integrated Phase 2.2 implementation (PRs #20–#23):** Typed evidence and terminal reply admission, product and variant context with final database rechecks, atomic Redis completion with legacy-history handling, multilingual recommendations, and integrated Owner Test Chat coverage are in `dev`. The reproduced seller promises and conflicting budget caps have regression fixes. Checkpoint #15 has technical approval. Independent verification and human review remain open. [Current verification status](STATUS.md#phase-22-implementation)
- **Schema & API impact:** Zero database migrations and zero breaking API changes. `POST/GET/DELETE /api/v1/accounts/:id/plugent/test_chat/turns` and `GET .../test_chat/usage` keep their existing contracts. Photo matching remains independent via `PhotoMatches`.
- **Reusable components Phase 2.3 must preserve:** `AssistantContext.for_owner_preview` (PostgreSQL `NOSUPERUSER NOBYPASSRLS` runtime), the four read-only tools (`BusinessTools`), `Agent::TurnEvidence` / `DirectReplyBoundary` / `VariantMatcher` / `RecommendationEvaluator` / `TerminalPlan` / `EvidenceRechecker` / `SessionContext`, `ConversationMemory`, and `PreviewTurns#complete_with_memory`.
- **Safe extension points for Phase 2.3:** Expand catalogue/knowledge ingestion, CSV mapping, publication/policy precedence, and PostgreSQL lexical candidate recall inside the existing four read tools while keeping their tool names, typed fields (`id`, `revision`, `stock_state`, `price_mode`, `price_bdt`, `custom_fields`, `variants`, `body_complete`, `ambiguous`, `expires_at`), visibility filters, result byte bounds, and RLS enforcement intact.
- **Constraints Phase 2.3 must not break:** Never expose exact internal stock counts in customer replies, never let `search_catalogue` alone authorize price/stock claims without `get_product_details`, never store prices/fees in `ConversationMemory` context, and keep provider secrets and private seller records excluded from tool payloads and client traces. [Measured results](STATUS.md#phase-22-implementation)

### Phase 2.3 · Seller data and retrieval · Member B

Make messy seller data reviewable and findable. Build on pasted-note drafts and the current CSV workflow, with one flexible CSV mapping path, explicit publication and policy precedence, and tenant-scoped lexical candidate selection before caps. The MVP is owner preview and confirmation of a mapped CSV or note, followed by reproducible read-tool results for relevant products and published policies, including records outside today's first-N windows.

B owns catalogue and knowledge ingestion, publication, search/read tools, and any required database migration. The 2.3 implementation merged through PR #43. Preserve existing tool names and fields when extending source metadata. PostgreSQL remains authoritative. Evaluate measured misses before considering text embeddings in PostgreSQL. Direct XLSX/PDF ingestion, OCR, external connectors, model-driven publishing, and a separate vector service remain outside the MVP.

### Phase 2.4 · Reliable Owner Test Chat and release evidence · Member C

Make preview recovery, effective controls, redacted diagnostics and release verification predictable. The standalone MVP exercises real Rails, Sidekiq and Redis using a scripted agent, with reproducible two-shop ownership, duplicate submit, cancellation, provider failure and kill-switch scenarios. The final integration verifies 2.2 with 2.3 data, including a desktop and mobile walkthrough, isolated runtime roles, reservations, latency and rollback behavior.

C owns preview controllers, job and turn store, effective settings, polling, trace presentation, and release evidence. Retries and recovery share the accepted-history commit point introduced in 2.2. Keep the existing endpoints and outcomes and redact diagnostics before serialization. Account deletion and retention need an owner decision before real-data use. Live channels, analytics infrastructure and production pilot activation are outside this phase.

### Shared contracts and review order

- A owns the shape of internal proposed conversation state. C owns preview acceptance, retry and cancellation. The shared history commit landed in PR #21. Review changes to this boundary together.
- B owns authoritative reads, publication and migrations. A can develop with current tools and fixtures. Coordinate any additive source-field change together. Evidence uses stable IDs and current revisions plus explicit unknown or incomplete results.
- Keep the existing account-scoped API, turn outcomes and provider-neutral tool contract. Review any additive interface changes with affected members. B coordinates schema and grants with the owner. A and C should need no planned migrations for their current MVPs.
- Work from the latest approved `origin/dev` in separate draft PRs. For #49, verify the combined candidate with two-shop imports, knowledge and conversation fixtures. The owner reviews and merges. [Phase 2.2 issue sequence](PHASE_2_2_AGENTIC_CONVERSATIONS.md#merge-sequence-and-review)

### Phase 2.5 · Engine reliability and runtime controls (#61–#68)

Phase 2.5 hardens Owner Test Chat model execution across seven stacked PRs (A–G, `#62`–`#68`) while keeping live external buyer channels and customer activation out of scope:

- **Sanitized failure diagnostics & capacity accounting (`ProviderErrorClassifier`, `PreviewDiagnostics` — #62):** Records wire bytes, estimated input tokens, HTTP status, stage, allowlisted failure class, allowlisted provider error code, and rate headers without logging raw buyer messages, secrets, or unredacted provider bodies.
- **Durable PostgreSQL spend authority & provider eligibility (`SpendLedger`, `SpendLedgerWindows`, `LlmProfile`, `LlmProfileRegistry` — #63):** Replaces Redis-only spend authority with forced-RLS PostgreSQL tables (`plugent.llm_attempt_ledgers`, `plugent.llm_budget_windows`, `plugent.llm_platform_budgets`) using atomic `platform -> shop` `FOR UPDATE` locking in integer micro-BDT across `Asia/Dhaka` daily/monthly windows, idempotent settlement, conservative unknown-usage retention, and one-time legacy Redis carryover. `LlmProfileRegistry` validates destination allowlists, model-bound pricing, secret-free SHA-256 fingerprints, and `fictional_only` default scope, building single-route routers (`allow_fallback: false`).
- **Shared rate limits, single active preview turn lock & pause gate (`ProviderRateLimiter`, `PreviewTurnScripts::INSERT_WITH_LOCK`, `TestChat.vue` — #64):** Coordinates short-window credential-alias and per-shop RPM/TPM limits and non-sleeping 429/503 cooldowns in Redis (failing closed when Redis is unavailable). Enforces one active preview turn per `(account_id, actor_id, session_key)` returning HTTP `409 preview_turn_busy` without duplicate job enqueues while preserving unsent draft text in `TestChat.vue`.
- **Dispatch fencing, reconciliation & stale-read suppression (`AttemptReconciler`, `ReconcileLlmAttemptsJob`, `TestChatController#presented_turn` — #65):** Commits `mark_dispatching!` with `claim_token` immediately before HTTP, classifies `401`/`403` as `provider_auth_failed`, reconciles stranded attempts (refunding only provably unused pre-dispatch rows while marking post-dispatch crashes `unknown` with spend retained), and rechecks live PostgreSQL evidence revisions on every preview read/replay to suppress stale replies (`stale_evidence`) and clear affected Redis memory.
- **Bounded offline verified responder (`OfflinePatterns`, `OfflineResponder`, `BudgetGuard` — #66):** Serves exact SKU or single verified `selected_variant` price, non-numeric availability, and unconditional published delivery fees through existing read-only tools with zero outbound model calls during provider pause or outages, while deferring bargaining, complaints, corrections, compound questions, ambiguous variants, and conditional policies to safe fallback.
- **Super Admin profile switching, drain & emergency pause (`LlmControlStore`, `LlmRuntimeControlService`, `SuperAdmin::PlugentLlmControlsController` — #67):** Stores singleton runtime controls and secret-free audits in forced-RLS PostgreSQL tables (`plugent.llm_runtime_controls`, `plugent.llm_control_audits`) inaccessible to shop owners. Supports fingerprint-bound verification, non-blocking drain-and-switch without worker restarts, instant rollback, optimistic `lock_version` concurrency checks, stale-worker generation fencing (`stale_generation`), and immediate emergency pause.
- **Integrated rehearsal (#68):** Replays identical Bangla, Banglish, and English fictional Owner Test Chat scenarios across scripted `economy` (Groq) and `balanced` (Gemini) profiles, rollback, and emergency-pause offline recovery without live paid calls.

### Phase 2.6 · Grounded seller conversations (#69–#79, merged at `7360278`)

Phase 2.6 extends Owner Test Chat across ten merged PRs ([#89](https://github.com/pointfex-hq/plugent/pull/89)–[#98](https://github.com/pointfex-hq/plugent/pull/98)) while keeping live buyer messaging and order creation out of scope:

- **Read-only quote & delivery precision (`CalculateQuote`, `QuoteReply`, `GetDeliveryFee`):** Calculates repeatable-read BDT quotes combining duplicate lines, verifying fixed prices/public variants/stock sufficiency (never exposing stock counts), applying order-wide flat or zoned fees once, falling back to flat mode on partial zones, clarifying peri-urban areas, and withholding unconditional fees/totals under qualifying `kind: 'delivery'` policies.
- **Session continuity, tones & safe handoff (`SessionDetails`, `SessionBudget`, `ReplyRealizer`, `PreviewReplacement`, `PreviewResume`):** Captures structured budget, quantity, and anchored delivery locality; supports explicit text-turn replacement and owner-only handoff resume (`POST /test_chat/resume` incrementing `context.version`); enforces preview-honest complaint/safety handoffs and `friendly`/`professional` objection/ETA tones without invented offers.
- **Owner-only knowledge gaps (`plugent.knowledge_gaps`, `20261215143000_add_plugent_knowledge_gaps.rb`):** Forced owner-only RLS table (`PlugentOwnerTablesV1`) capturing allowlisted missing topics (`warranty`, `allergens`, `delivery_eta`, `return_policy`) without storing raw buyer text, exposed only to the shop owner (`GET /knowledge/gaps`, `DELETE /knowledge/gaps/:id`).

## Work deferred until evidence supports it

| Deferred | Evidence that would justify reviewing it |
| --- | --- |
| Separate vector database, approximate search, or service split | The measured target-host peak at expected catalogue size misses the latency, recall, or capacity target after tuning shop-scoped PostgreSQL queries and worker concurrency. Compare simpler remedies first. |
| Object detector or visual reranker | Independent failures are concentrated in multi-item scenes or near-lookalikes. A bounded candidate improves those cases while meeting recall, false-acceptance, privacy, and cost gates. |
| Hosted model on the default path or billing upgrade | Fresh cases show a repeatable gain in interpretation, retrieval, or grounded reply quality over the local path. The approved provider meets data-use, retention, latency, quota, and cost limits with a tested rollback. |
| Arbitrary agent actions, a workflow framework, or autonomous checkout | A verified customer workflow cannot be served by the typed actions and Rails-owned confirmation flow. Any new action must have an authorized owner, a bounded contract, and a test for duplicate and stale events. |
| Virtual try-on, phone voice, and unattended broad rollout | Virtual try-on is outside the current SRS. Voice stays deferred until the core channels and handoff pass and the team approves the new consent, scope, and cost. Broad rollout needs successful supervised pilots on the target host. |
