# Plugent architecture

Use this as the team’s architecture reference. The [Main SRS](<../../plan/Plugent Main SRS by Team Pointfex.md>) defines requirements. [Team status](STATUS.md) records what has been verified, and [open issues](OPEN_ISSUES.md#next-tickets-in-dependency-order) orders implementation. The Interpreter, unified settings, and provider rollout below are target designs. Existing capabilities and evidence are recorded in Team status.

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

This is **Phase 2 work under P2-03**, with P2-05a Owner Test Chat as the preview surface and P2-06 as the acceptance checkpoint. Phase 3 connects approved behavior to live channels and real staff handoff. Phase 4 owns confirmed orders and bookings. The first Phase 2 slice preserves the current rules behind the interface. A model-assisted interpreter is a candidate to evaluate. The existing Gemini wording capability does not perform this job.

The proposed interface is `Interpreter.call(message:, context:) → ordered list of typed actions`. A message carries normalized text or caption, event type, and locale. Trusted context is constructed by Rails from the authorized conversation and includes confirmed product or variant references, confirmed delivery area, pending question, and enabled capabilities. User text cannot supply trusted shop identity or override context.

- Use existing deterministic routing first for exact SKU, clear FAQ and fee questions, known follow-ups, and requested handoff. Put current behavior behind the interface before changing it.
- Start with named read actions such as `find_product`, `check_variant`, `quote_delivery`, and `get_policy`, plus `clarify` and `request_handoff`. Use typed, bounded fields like a search term, a size/colour, or an area hint. Resolution of products, verified addresses, and quoted values belongs to Rails.
- An optional model may later propose the same typed actions for ambiguous language. It has a bounded deadline and call count, uses a strict schema, and cannot write orders, trigger notifications, or make arbitrary tool calls. Validate its action names, fields, count, and context before execution. Reject unknown or unauthorized actions, then use the deterministic response or ask a focused question.
- The existing Gemini wording adapter is a separate capability. Text and photos must have working local paths with provider credentials unset.

### How to handle new customer questions

- Reuse the approved actions for new phrasing, typos, corrections and compound requests. The interpreter may propose that a buyer means a product, variant or location. Rails resolves the candidate against the authorized shop before answering. Keep confirmed details in bounded conversation context and replace them when the buyer corrects them.
- Read changing facts such as price, stock, variants and delivery fees from current shop records. Retrieve approved shop knowledge for policy, warranty and service questions. Update the shop’s knowledge when a policy is missing. Improve search when a correct record exists but is repeatedly missed.
- Combine verified facts in one reply and ask one focused question if that would help. For example, an item price can be answered while asking which part of Gazipur the buyer means. Unavailable facts get a clear fallback. A real staff handoff requires a recorded transition, and staff takeover still takes priority. Owner Test Chat only previews that behavior.
- Compare rules and the candidate on 30–50 fresh fictional multi-turn conversations in Bangla, Banglish, English and mixed language. Include retail and service shops, changed details, missing data, unsupported requests and human requests. Record correct intent, correct grounded answers, unnecessary clarification, handoff, latency and calls. Repeat selected cases when using a model. Keep the 152 ordinary cases as regressions and leave the holdout and locked sets untouched. Enable a candidate only after it improves fresh results and preserves the safety checks. [Phase 2 plan](../../plan/02-ai-product-discovery.md) · [Implementation tickets](OPEN_ISSUES.md#next-tickets-in-dependency-order)

## Feature settings and provider replacement

Keep typed, versioned shop defaults for assistant, photo matching, and optional AI interpretation, with explicit per-channel overrides. Effective policy combines the live-send environment switch, shop setting, channel setting, and conversation mode. An explicit disable wins. Missing, stale, or unreadable policy must not authorize live sends. Optional AI, photo matching on live channels, and live sends start disabled until their acceptance checks pass. Disabling a feature leaves the corresponding local text or staff path available when authorized.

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

## Work deferred until evidence supports it

| Deferred | Evidence that would justify reviewing it |
| --- | --- |
| Separate vector database, approximate search, or service split | The measured target-host peak at expected catalogue size misses the latency, recall, or capacity target after tuning shop-scoped PostgreSQL queries and worker concurrency. Compare simpler remedies first. |
| Object detector or visual reranker | Independent failures are concentrated in multi-item scenes or near-lookalikes. A bounded candidate improves those cases while meeting recall, false-acceptance, privacy, and cost gates. |
| Hosted model on the default path or billing upgrade | Fresh cases show a repeatable interpretation or retrieval gain over the local path. The approved provider meets data-use, retention, latency, quota, and cost limits with a tested rollback. |
| Arbitrary agent actions, a workflow framework, or autonomous checkout | A verified customer workflow cannot be served by the typed actions and Rails-owned confirmation flow. Any new action must have an authorized owner, a bounded contract, and a test for duplicate and stale events. |
| Virtual try-on, phone voice, and unattended broad rollout | Virtual try-on is outside the current SRS. Voice stays deferred until the core channels and handoff pass and the team approves the new consent, scope, and cost. Broad rollout needs successful supervised pilots on the target host. |
