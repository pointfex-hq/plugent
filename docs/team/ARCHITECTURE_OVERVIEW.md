# Plugent architecture

Use this as the team’s architecture reference. The [Main SRS](<../../plan/Plugent Main SRS by Team Pointfex.md>) defines requirements. [Team status](STATUS.md) records what has been verified, and [open issues](OPEN_ISSUES.md#next-tickets-in-dependency-order) orders implementation. The T1 Interpreter seam has local Track D sign-off. The follow-up sections define the next work. [T1 sign-off](STATUS.md#phase-2-t1-sign-off)

## Modular monolith

Keep one Rails application with the existing Vue workspace, PostgreSQL, and Sidekiq. The local Python encoder is an internal compute worker. It has no authority to read shop records or send customer messages.

| Boundary | Responsibility |
| --- | --- |
| Channel adapter | Translate native inbox events into scoped turns. Verify channel and conversation binding and deduplicate events. Own message rendering, retries, and sending. Owner Test Chat uses a separate preview sink. |
| Assistant | Apply safety, handoff, and usage checks. Interpret messages, call approved read actions, and compose a reply from verified facts. Recheck handoff and feature settings before publishing a result. |
| Catalogue and business data | Own account-scoped products, variants, stock, photos, aliases, active FAQ entries, and delivery settings. Return current values with source revisions under ShopContext and PostgreSQL row-level security. |
| Orders and bookings | Own quotes, availability and stock checks, confirmation, writes, cancellation, and receipts. Revalidate the versioned quote and stock or slot at commit. Use an idempotency key and transaction for each explicit confirmation. |
| Encoder worker | Normalize and embed approved catalogue images and temporary query images. Return bounded numeric vectors and version metadata. Rails decides eligibility, ranking policy, card contents, and retention. |

One turn flows from the channel or preview adapter through guards, interpretation, scoped retrieval, and grounded rendering. A waiting or takeover state, disabled feature, or stale turn can block the result before it reaches the customer. Preview never sends through a customer channel or commits a transaction. [Phase 2 contract](../P2-01_TEST_CHAT_CONTRACT.md) · [Channel handoff](../../plan/03-meta-inbox-handoff.md) · [Orders](../../plan/04-orders-pilot.md)

## Code and shop data

| Keep in code | Read as data |
| --- | --- |
| Tenant and role checks, safety priority, takeover and resume transitions, allowable actions, explicit confirmation, idempotency, and unknown-data fallbacks | The shop’s prices, inventory and variants, delivery zones and fees, hours, approved policies, product aliases, and active knowledge |
| Validation of action arguments, source freshness, response limits, and eligibility for photo cards and purchases | Owner-managed capabilities, language and tone preferences, and published shop settings with revisions |
| Provider schemas, adapters, deadlines, and fallbacks | Approved deployment choices and versioned per-shop rollout settings. Keep credentials in private runtime configuration. |

Use the same catalogue and policy actions across shop types. Enable different combinations of product, variant, service, and booking capabilities through shop settings. A shop’s FAQ or uploaded content can supply facts. Its text cannot change permissions, payment rules, or what the assistant is allowed to execute.

## Interpreter contract

T1 under **P2-03** puts the deterministic rules behind `Interpreter.call(message:, context:)`, which returns an ordered list of typed actions. **P2-05a** Owner Test Chat is the preview surface, and **P2-06** is the acceptance checkpoint. Phase 3 owns live inbox delivery and staff handoff. Phase 4 owns confirmed orders and bookings. [Local T1 evidence](STATUS.md#phase-2-t1-sign-off)

A message carries normalized text or caption, event type, and locale. Rails builds trusted context from the authorized conversation and shop. It carries verified product, variant and delivery-area references when available and can include a pending question and enabled capabilities. Rails reuses confirmed references until a buyer correction replaces them. Pricing, stock and fees are read again on each turn. Customer text cannot set shop identity or override trusted context.

Use the deterministic path first for exact SKU, clear FAQ and fee questions, known follow-ups, and requested handoff. Actions such as `find_product`, `check_variant`, `quote_delivery`, `get_policy`, `clarify`, and `request_handoff` have typed, bounded arguments. Rails validates action names, arguments, counts, and shop and conversation scope before executing them. The contract permits approved reads and local reply handling. Text and photo previews retain local paths with provider credentials unset.

## Phase 2 answer-quality follow-up

### Owner knowledge intake

Owners can paste or dictate notes alongside the existing forms and import workflow. Rails splits notes into candidates before any provider call and keeps sensitive clauses out of that request. The provider classifies one row per original item. Rails validates the correspondence and requested metadata, retries once on invalid output, and still returns separate drafts when the provider is unavailable or disabled. Approval remains explicit. The review screen displays original excerpts, highlights numbers and dates, identifies private notes and checks conflicting amounts against the current catalogue. Timed offers require expiry. Published entries can carry shop-scoped search aliases. [Two-width browser evidence](../../plan/evidence/phase2-answer-quality/knowledge-intake-browser/README.md)

### Publication and retrieval

Keep knowledge drafts separate from published entries. Exclude private, unpublished, expired, and wrong-shop entries before building any customer-answer context. Resolve applicable shop-wide, category, and product notes under the current shop, including explicit product exceptions. Current shop records supply price, stock, variants, and fees. Published knowledge supplies approved shop policies and explanations.

Extend existing PostgreSQL title search to the body, filtered by shop and applicable category or product. Normalize Bangla and Banglish text and use shop aliases where needed. Preserve exact SKU lookup. Consider semantic search or reranking only when evaluation shows repeated misses despite a correct published entry. Reuse the “What this reply used” panel to show the sources and revisions used in the answer.

### Natural, grounded replies

Keep the typed Interpreter and the grounded local path. A customer turn may make at most one model call. When Rails understands the request, that call may compose a reply from approved facts. When the request is unclear, the call may propose typed actions. Rails validates those actions, fetches facts, and renders the reply locally. Rails controls exact values and policy commitments in either path.

The model may explain trade-offs or clearly frame general advice. Shop-specific facts and commitments require an approved source. Number checks can catch altered amounts, while keyword bans can catch particular wording. Neither can verify the meaning of a promise. For example, “staff will call shortly” adds an unsupported commitment without changing a number. Validate the claim against the source and its conditions, and use a grounded local reply when the output fails validation.

Answer verified parts together and ask at most one useful question. Reuse confirmed details and avoid repeating the same unresolved question in unchanged context. Give safety, payment proof, refund action requests, explicit human requests, and staff takeover priority. General return-policy questions can receive a grounded answer from a published policy. Owner Test Chat previews handoff state.

### Provider reliability

Keep model-written replies off by default for legacy `GroundedReply` paths. For the Phase 2.1 agentic runtime (`AgentRuntime`), select the active provider and model server-side (`PLUGENT_LLM_PROVIDER` across `groq`, `gemini`, or an optional `openai_compatible` endpoint such as local Ollama). Track A verifies paid quotas, costs, and retention before pilot enablement. Bound every provider call with a deadline and circuit breaker, and return a safe fallback on `429`/`503`, timeout, or invalid output without leaking credentials. Use fictional inputs for development and evaluation.

### Acceptance and rollout

Compare the current path and candidate only in Owner Test Chat on 30–50 fresh fictional multi-turn conversations across Bangla, Banglish, English, and mixed language. Cover retail and service shops, buyer corrections, missing data, and staff requests. Repeat selected difficult model cases. Use code checks for facts, tenant scope, private or expired knowledge, and staff routing. A Bangla-speaking reviewer assesses usefulness, tone, and unnecessary clarification. Classify each miss as interpretation, missing shop data, retrieval, or wording. Record latency and model usage alongside the comparison.

Keep the 152 ordinary cases and focused Rails specs as regression gates, and keep the locked and holdout sets frozen. A pilot requires a repeatable improvement on the fresh comparison, passing regression and safety checks, and recorded rollback evidence. [Build order and acceptance criteria](../../plan/02-ai-product-discovery.md#phase-2-answer-quality-follow-up) · [Implementation tickets](OPEN_ISSUES.md#phase-2-answer-quality-tickets)

## Feature settings and provider replacement

Test Chat reads the versioned shop policy before work and before presenting results. The Owner controls photo matching through `assistant_channel_overrides.test_chat.photo_matching`. Preview photos retain the existing default and still require the local encoder and volatile photo store. Set `PLUGENT_TEST_CHAT_DISABLED=true` in Rails and Sidekiq to suppress previews even when the shop policy allows them. Recreate both processes with the flag unset to restore previews. The local grounded text path works with model replies disabled.

Keep typed, versioned shop defaults for the assistant, photo matching, optional AI interpretation, and model-written replies, with explicit per-channel overrides. Effective policy combines the live-send environment switch, shop setting, channel setting, and conversation mode. An explicit disable wins. Missing, stale, or unreadable policy must not authorize live sends. Optional AI, including model-written replies, photo matching on live channels, and live sends start disabled until their acceptance checks pass. Disabling a feature leaves the corresponding local text or staff path available when authorized.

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

## Work deferred until evidence supports it

| Deferred | Evidence that would justify reviewing it |
| --- | --- |
| Separate vector database, approximate search, or service split | The measured target-host peak at expected catalogue size misses the latency, recall, or capacity target after tuning shop-scoped PostgreSQL queries and worker concurrency. Compare simpler remedies first. |
| Object detector or visual reranker | Independent failures are concentrated in multi-item scenes or near-lookalikes. A bounded candidate improves those cases while meeting recall, false-acceptance, privacy, and cost gates. |
| Hosted model on the default path or billing upgrade | Fresh cases show a repeatable gain in interpretation, retrieval, or grounded reply quality over the local path. The approved provider meets data-use, retention, latency, quota, and cost limits with a tested rollback. |
| Arbitrary agent actions, a workflow framework, or autonomous checkout | A verified customer workflow cannot be served by the typed actions and Rails-owned confirmation flow. Any new action must have an authorized owner, a bounded contract, and a test for duplicate and stale events. |
| Virtual try-on, phone voice, and unattended broad rollout | Virtual try-on is outside the current SRS. Voice stays deferred until the core channels and handoff pass and the team approves the new consent, scope, and cost. Broad rollout needs successful supervised pilots on the target host. |
