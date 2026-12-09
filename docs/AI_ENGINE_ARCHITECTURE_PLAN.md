# Plugent AI engine architecture plan

Review draft · 9 December 2026 · Team Pointfex
Baseline: `pramit/phase1-catalogue` at `81e4de841b16420a8cb4af7c0ef3b1f9600b35cb` and Main SRS v1.3 (7 December 2026). Phase 1 is implemented and locally tested. Team release acceptance remains separate. Independent Gate 1 is deferred. This document records design proposals only.

## 1. Recommendation and Phase 1 handoff

Build a thin Rails workflow with a replaceable Gemini REST adapter, PostgreSQL as the durable source of truth, and Sidekiq for slow work. Start with **Owner Test Chat for two synthetic shops**. Answer exact SKU, price, variant, stock and FAQ questions in Bangla, Banglish and English, handle one scoped follow-up and admit missing answers. Use lexical retrieval and a fake provider for most automated tests. After approval, validate the real model with synthetic data. Owner previews use a separate session and sink, so they cannot send channel messages or create orders. Add low-confidence photo retrieval next. Leave voice, real channel sends and transactions for their respective approvals.

| Already in checkout | Reuse and remaining work |
| --- | --- |
| Native Account and the human workspace routes under `/api/v1/accounts/:account_id/plugent` | Keep native identities and Owner/Staff roles. Use existing human membership checks for Test Chat. Add a separate narrowly scoped job identity derived from a verified native inbox/conversation mapping for Phase 3. |
| `CatalogueItem`, `CatalogueVariant`, `CatalogueImage` | Reuse the persisted catalogue and BDT decimal helpers. The assistant needs a projection restricted to visible, available records and approved fields. Recheck status, variant, inventory and revision before rendering answers. Account-scoped authenticated private catalogue media needs a separate approved channel delivery path. |
| `SetupProfile`, `BusinessSetting`, `KnowledgeEntry`, `ImportPreview` | Reuse saved language, tone, delivery fee and active knowledge. A preview import is never a source. Add explicit draft and published assistant settings, a supported prompt version and a rule for conflicting policies. Never feed raw Owner instructions authority over security or commerce. |
| `ShopContext` and forced row-level security | Existing context verifies human account membership and sets transaction-local context. Add a scoped service entry point, with a restricted runtime role and positive/negative job tests. Each lookup uses a short transaction. Release it before provider calls. Never reuse a human actor ID as a service identity. |
| `vector` in schema | The extension is declared and the local PostgreSQL setup uses pgvector. Plugent has no assistant embedding index yet. Verify extension version, privileges, indexes and restore on selected staging before relying on them. Build a separate Plugent index with model/version, source revision and account ownership. |

Local anchors: [routes, lines 59–70](../PlugentBrain/config/routes.rb#L59), [models](../PlugentBrain/app/models/plugent), [ShopContext, lines 8–46](../PlugentBrain/app/services/plugent/shop_context.rb#L8), [catalogue RLS, lines 56 onward](../PlugentBrain/db/plugent/catalogue_schema_v1.rb#L56), [schema, line 19](../PlugentBrain/db/schema.rb#L19), [local evidence](../plan/evidence/phase1-progress.md), [SRS](<../plan/Plugent Main SRS by Team Pointfex.md>), [Phase 2](../plan/02-ai-product-discovery.md), [Phase 3](../plan/03-meta-inbox-handoff.md), [Phase 4](../plan/04-orders-pilot.md), [voice/deployment](../plan/08-ai-voice-and-deployment.md).

### Owner Test Chat preview and reply details

Keep Owner Test Chat in a separate preview session. Start from the published settings and let the Owner try temporary edits to tone and a policy or FAQ. Label each run **Published settings** or **Draft preview** and display the version it used. Add **Reset draft** and an explicit **Apply changes** action with a review of the differences. A test reply, a reset, or closing the tab never publishes a draft. Applying changes requires current Owner permission and checks that the published version has not changed since the draft was opened. If it has, ask the Owner to reload and review the differences. Pin each queued run to its input version and ignore late replies after the shop or preview session changes. Preview uses a separate message sink, so it cannot send to an inbox or write an order.

Under each reply, offer a collapsible **What this reply used** panel. Build it from recorded run data and validated sources. Show the product, variant, FAQ or policy actually used, its saved or draft status, and short reason labels such as **Exact SKU match**, **Asked for a size**, **Couldn't verify stock**, or **Would hand off**. When a lookup fails or there is no source, say so explicitly. Scope source links to the current shop and Owner. Keep internal prompts, private reasoning, raw tool payloads, media links and credentials out of the panel. Preview facts are labelled and separate from live knowledge.

Acceptance: change a delivery fee in a draft, compare the draft and published replies to the same question, and verify both show the right source and amount. Reset the draft and confirm the published fee is unchanged. Apply a draft explicitly and check the next published-mode reply. Reject stale saves and Staff access. Confirm a foreign shop cannot see the source or preview, an uncertain answer explains the fallback, and preview creates no live send or order.

Captain’s Playground and reply details inspired this workflow. The public documentation describes the user experience. [Captain Playground](https://www.chatwoot.com/hc/user-guide/articles/1738101547-creating-an-assistant-with-captain)

## 2. SRS and Bangladesh commerce benchmark

AiPraktor markets Bangla commerce messaging, photo recognition, order handling, courier links and human handoff. This supports investigating the workflows, with no independent evidence of its accuracy, performance or implementation. Pathao Commerce and IDLC’s sector review support the relevance of social channels and local couriers. Use COD and local merchant language in test fixtures. Validate actual workflows with the two pilot businesses. Estimates below are engineer-days for the incremental feature, assuming ready fixtures, and exclude provider approvals. Rows overlap.

| Capability | Scope | Rough effort |
| --- | --- | --- |
| Guided discovery and product cards | IN SRS FR-13/17/25. Phase 2 preview cards, Phase 3 channel renders. | 2–4 days plus 1–2 per channel |
| Exact SKU, visual ranking and buyer choosing from up to three candidates | IN SRS FR-18–20. Top three is a proposed implementation default within the SRS limits. | 4–7 days plus labelled photos |
| Bangla, English, Banglish and mixed input | IN SRS FR-10/14. Phase 2. | 2–4 days including human grading |
| Inbound voice notes | PROPOSED SRS CHANGE for a clearly defined chat-audio feature. Optional live phone pilot in plan/08 is a separate item. | 3–6 days for notes, separate estimate for phone |
| Order workflow and receipts | IN SRS FR-28–35, Phase 4. PDF with text fallback first. Image receipts are LATER unless approved as a deliverable or needed by the channel rendering matrix. | 7–12 days; image rendering 1–3 more |
| Steadfast/Pathao courier booking and tracking | LATER, explicitly excluded from v1 in BL-04. | 3–6 days per provider after credentials and API review |
| Staff takeover, timer and manual return | IN SRS FR-39–41, Phase 3. | 4–7 days |
| Owner practice sandbox | IN SRS for isolated Test Chat, FR-08. Broader demo sandbox is LATER. | 2–4 days |

Sources: [AiPraktor](https://www.aipraktor.com/) · [Pathao Commerce](https://commerce.pathao.com/) · [IDLC Bangladesh e-commerce review](https://idlc.com/mbr/download/2025/MBRApril2025.pdf#page=4)

## 3. Engine, models and cost

Scores are design judgment, 1–5, equally weighted for authority control, SRS capability fit, low integration overhead and replaceability. Checkout Ruby is 3.4.13. Library/provider compatibility and latency remain to be demonstrated in a later implementation spike.

| Option | Evidence and trade-offs | Control / fit / overhead / replaceability |
| --- | --- | --- |
| Rails orchestration + thin REST adapter | Existing project license and dependencies. Explicit HTTP schema, timeouts, usage and context. Gemini supports text/image/audio input, tool calls, structured output and streaming on supported endpoints. Use one nonstreamed structured result initially. Small surface, some adapter tests to maintain. | 5 / 5 / 5 / 4 |
| RubyLLM | MIT, 2.2.3 Nov 18, 2026, Ruby ≥3.2, several November releases. Registry documents Rails, tool calls, streaming, multimodal and schemas, with provider differences. Additional framework surface. Use only as an adapter if a second provider becomes a funded requirement and the same security/metrics tests pass. | 4 / 5 / 3 / 5 |
| Raix | MIT, 3.0.0 Sep 22, 2026, following July releases. Smaller registry artifact. Ruby composition option, but exact Gemini endpoint coverage, structured output, streaming, vision/audio combination and Rails integration were not verified. | 4 / 2 / 3 / 3 |
| Official provider clients or documented HTTP | Anthropic’s official Apache-2.0 Ruby gem lists 2.18.0 Dec 7, 2026 and several recent releases. Useful for Claude tool schemas, streaming and image inputs. No native voice support established here. Google’s Gemini Developer API Ruby SDK was not verified in the official language list, so use its documented REST endpoint. Pin after dependency/contract review if a gem becomes necessary. | 4 / 4 / 3 / 3 |

Compare `gemini-3.1-flash-lite` as the primary with `claude-haiku-5-5` as an evaluation-only text/image challenger. Google documents multimodal input at the selected endpoint. Claude’s published short-context pricing is $0.10/M input and $0.50/M output. Neither provider capability proves local language quality. Compare the same frozen Bangla, English and Banglish fixtures, including script switching, numbers and mixed spelling, and measure latency and tool adherence. Production fallback is a verified local response, a clarification or handoff. Keep the Claude adapter out of the first implementation. Use `gemini-embedding-2` for the optional image/text index after evidence shows it beats exact and lexical lookup. Do not enable external web grounding or general browsing tools.

Use synthetic data on free prototype accounts. Review paid service terms, usage logging, retention, deletion and regional access before any customer data leaves Plugent. Confirm account-specific limits using official plan details during onboarding. Set conservative local budgets independently of advertised provider quotas.

### Estimated provider cost per completed reply

Bangladesh Bank 9 December 2026 WAR was ৳124.61/USD. Gemini 3.1 Flash-Lite inputs cost $0.25/M text/image tokens and $0.50/M audio tokens. Output is $1.50/M, including thinking tokens. Formula: sum USD model and embedding cost times 124.61. No prompt-caching discount or hosted search assumed. Lookup in the existing database has no per-call provider fee. Token volumes are illustrative and include any billed thinking in output.

| Scenario | Assumption | Estimated BDT |
| --- | --- | --- |
| Exact SKU, local response | No provider request | ৳0.000 model cost |
| Typical text | 1,000 input + 200 output | ৳0.069 |
| Long text | 4,000 input + 400 output | ৳0.199 |
| Photo | 1,000 text + 500 image + 250 output, one query image embedding at $0.00012 | ৳0.108 |
| Short voice note, future | 1,000 text + 750 audio input + 250 output | ৳0.125 |
| Two typical text calls or one billed retry | Twice 1,000 input + 200 output | ৳0.137 |
| Typical text with one 200-token query embedding | Add $0.20/M; indexed source cost amortized separately | ৳0.074 |

At these assumptions the 5–20 paisa target is plausible for bounded model-only text. A second long call is about ৳0.399. Image indexing costs recur on changes. Meter actual usage and negotiated billing, including failed attempts and caching storage if enabled. Hosting, storage, FX charges, tax and Meta fees are separate. For example, hypothetical ৳1,000/month infrastructure divided by 10,000 completed replies adds ৳0.10 each. WhatsApp in-window service replies may have no channel fee under published rules, while chargeable templates need the current destination/category rate. Aggregate total for that hypothetical in-window text example is about ৳0.169 before tax and FX fees. No production spend or end-to-end latency was measured.

Sources checked 9 December 2026: [Google pricing](https://aistudio.google.com/docs/pricing) · [Gemini API documentation](https://ai.google.dev/gemini-api/docs) · [Gemini terms](https://ai.google.dev/gemini-api/terms) · [RubyLLM registry](https://rubygems.org/gems/ruby_llm) · [Raix registry](https://rubygems.org/gems/raix) · [Anthropic registry](https://rubygems.org/gems/anthropic/versions/2.18.0) · [Haiku 5.5 capabilities and pricing](https://platform.claude.com/docs/en/models/haiku-5-5/overview) · [Anthropic data handling](https://platform.claude.com/docs/en/manage-your-data) · [Bangladesh Bank](https://www.bb.org.bd/en/index.php/econdata/exchangerate) · [WhatsApp pricing](https://whatsappbusiness.com/products/platform-pricing/)

## 4. Pipeline, failure behavior and latency

| Stage | Placement, proposed p95 budget | Contract and failure behavior |
| --- | --- | --- |
| Verify and persist inbound | Rails request, 0.3s | Verify provider signature against raw body, resolve owned inbox/conversation, persist durable event with a unique provider/account/delivery key. Ack only after durable storage. Duplicate ack without scheduling another logical turn. Test Chat validates Owner session and writes separate preview events. No model work. |
| Queue and coalesce | Sidekiq, 2.5s including ~1s debounce | Enqueue by persisted ID and reconcile missed enqueues. Use a short burst window with a cap. Process by local sequence and source occurrence time with stable ties. Late or duplicate events never reopen a closed draft or advance the window backwards. Preserve ordered inputs, no lock held while waiting. |
| Normalize and guard | Worker, 0.2s | Preserve original language and normalize Bengali digits/known identifiers without altering meaning. Load consent, quota reservation, current handoff generation, disabled state and eligible platform window. Hours inform policy and handoff, with shop-approved after-hours behavior. Safety heuristics may flag content, and every tool still gets authorized independently. |
| Route and retrieve | Worker, 0.5s text | Exact SKU before fuzzy search. Fetch active knowledge and visible item/variant rows under verified account context. Memory is last selected item IDs and bounded recent turns, with live reauthorization. Explicit UI action/structured confirm takes a deterministic route. No general URLs, SQL or cross-tenant retrieval. |
| Draft answer | Worker, 5.0s | Proposal: one short structured model call, at most one additional call only when enabled and budgeted. Proposed short connect and total deadline; one jittered transient retry only if quota, deadline and idempotency allow. Honor retry hints and use circuit-breaker for recurring failures. No external search, sending or writes. |
| Validate and render | Worker, 0.3s | Require recognized intent, permitted source references and current source revisions. Render facts from Rails using currency, quantity and policy templates. Drop unsupported outputs and use the local response. Clarify ambiguous attributes or transfer a complaint. |
| Authorize and send | Worker/outbox, 1.2s text | Write one intent per logical turn/destination. Recheck tenant, control generation, authority, source freshness and channel window before dispatch. Serialize send claim with handoff transition. Use provider idempotency where supported. A request already in flight at takeover may be accepted. Surface that state. When acceptance is uncertain, reconcile against provider IDs/status/native records; require operator review if unresolved. Avoid blind retries. |
| Observe and evaluate | Async after committed state | Log scoped run ID, timing, model/version, token counts, estimated cost, outcome and safe reason codes. Reserve budgets before calls and reconcile with usage afterwards, including failures. No raw photos, attachments, full prompts, customer names, addresses, phone numbers, tokens or signed links in logs or evaluation exports. |

The 10s sum is a planning budget, not a measured percentile. Measure p50, p95 and rate over 30s on the same workload; include guard waits, debounce, queue and send in end-to-end timing. Give photo an initial extra 4s internal allowance pending benchmark. Limit uploads by bytes, pixels/type or audio duration, and use private storage with scoped access and short expiry. Record retention ownership for originals, derived vectors and backup copies; test deletion within NFR-10’s seven days. Keep supplier secrets out of model context, logs and the browser. Separate observability counts from operator-only customer history.

## 5. Durable states and read-only tools

**Conversation.** Store account/inbox/conversation key, control state, generation, reason, actor and deadline in PostgreSQL. AI active → waiting for human on complaint, refund, uncertainty or explicit request → human active on staff claim. Staff reply or claim advances generation and invalidates pending AI work. Owner can disable automation; authorised human can return it explicitly or set a deadline. Timed return compares the original generation and deadline and checks policy, channel eligibility and no later staff activity. Indefinite hold has no timer. Return increments generation and applies required disclosure before the next allowed reply. Waiting list reports elapsed time and window. Writes and effects are audited under actor and account.

**Drafts.** Collecting → quoted(snapshot/version, BDT totals, expiry) → awaiting explicit confirmation → committed order or booking request. Changed stock, price, fee or timeslot → requote with a new version and require new confirmation. Cancel/expire before commit closes draft. Require a verified payload tied to one presented version, or an unambiguous affirmative to the only outstanding current summary; clarify otherwise. A replay returns the existing result. Commit rechecks locked stock or slot and writes order, history and receipt-send intent in one transaction; unique confirmation identity and nonnegative stock constraints prevent duplicates and oversell. Confirmed orders follow SRS §7.8 status rules, with transactional cancellation/restock only where allowed. Bookings remain requests until confirmed by the business. Use Asia/Dhaka for requested slots and UTC for persisted instants.

| Proposed tool | Inputs / result | Authority and limits |
| --- | --- | --- |
| lookup_item | Exact SKU or validated item ID, optional variant / visible facts and revision | Owner preview or trusted scoped worker; read-only; proposed 300 ms DB budget |
| find_items | Bounded normalized query, filters and cursor / max five eligible records | Same scope; read-only; tenant filter applied before ranking; 500 ms |
| lookup_knowledge | Bounded query and permitted topics / active entries and revision | Same scope; read-only; 500 ms |
| read_shop_policy | Explicit topic / publishable delivery, opening-hours and policy fields | Same scope; read-only; 300 ms |
| photo_candidates | Approved private media handle / top three candidates or no match | Dedicated Phase 2 job; resolves handle inside verified account; never accepts URL; read-only catalogue result |
| read_order_status | Verified customer-to-order reference / minimal status and ETA if verified | Phase 4, scoped service plus customer ownership check; read-only; 300 ms |

Caller context supplies account and actor; tools never accept those values from model input. Tool arguments and response schemas are allowlisted. A tool failure yields a safe decline or handoff. Writes, stock reservations, payments, sends, bookings and confirmations are Rails-only actions through separate authorised paths.

## 6. Corner cases and evaluation

| Cases | Required outcome and enforcement |
| --- | --- |
| TC-01/02/15 · Foreign account, wrong role, malformed import, hidden or archived item | Deny in membership/service context and forced RLS. Reuse import validator; retrieval and final renderer filter status and revision. |
| TC-03/04 · Channels, settings preview/apply/off | Native channel adapter per inbox; separate preview sink; published config revision and send guard. No order or live send from Test Chat. |
| TC-05/06 · Mixed language, “in black?”, missing data, malicious instruction in text or image | Bounded recent references plus fresh scoped lookup, schema and allowlist, verified template or clarification. Judge reference resolution and language in eval. |
| TC-07/09 · Exact SKU, similar photos, blurry photo, unrelated photo, alternatives and over-budget items | Exact rule first, then tenant-filtered vector ranking with threshold/margin and top-three confirmation. No match or ask for a better photo when uncertain. Filter price and availability from current rows. |
| TC-08/18 · Quota, provider timeout, awkward voice, 50 active conversations | Atomic local quota reservation plus usage ledger, limited retries and deterministic fallback. Future voice pipeline asks to repeat uncertain amounts or names. Worker pools separate media and text. Verify saturation and queue delay. |
| TC-10/11 · Missing fields, double yes, duplicate webhook, last unit, stock or fee changed | Draft validator, unique event and confirmation keys, row locks/constraints, versioned requote. No implicit confirm. |
| TC-12/13 · Receipt, COD, booking, unsupported state jump | Stored snapshot renderer, COD allowlist, booking request and history state machine, deny invalid transitions. |
| TC-14 · Staff replies during generation, takeover timer and waiting list | Generation guard and resend reconciliation before dispatch; stale timer cannot resume. Flag already in-flight sends. |
| TC-16/17 · Analytics, opt-out, 24h window and disclosure | Scoped event aggregates, opt-out/stop rules. Messenger and Instagram apply standard window; Human Agent exception requires approval and manual sending only. WhatsApp freeform within its service window; outside it require approved eligible template and opt-in as applicable. Validate latest rules before staging; policy failures fail closed. |
| TC-19/20 · Deletion/restore and owner usability | Private expiring links, deletion jobs and documented backup retention, staged restore reconciliation, and real phone/desktop review with owners. |
| Burst/restart and unknown send acknowledgement | Persist first, debounce with cap and never discard valid events. Reconcile uncertain deliveries by channel reference or operator review. |
| Customer asks for something outside shop | Scope router declines or hands off; provider has no external lookup or commerce capability. |

[Messenger and Instagram policy history](https://developers.facebook.com/documentation/business-messaging/instagram-messaging/changelog) · [WhatsApp service windows and pricing](https://whatsappbusiness.com/products/platform-pricing/)

Freeze synthetic fixtures with two accounts, overlapping SKUs, hidden/archived/stale rows, source revision, intended language and expected permitted facts. Start with 100 grounded prompts balanced across Bangla, Banglish, English and mixed input, with a separate holdout. Store expected facts and permitted actions as structured fields; track originating requirement and judge rubric. Measure zero unsupported critical facts and zero foreign reads or writes (SRS NFR-04/07/09). Run 100 duplicate/retry/race cases against real PostgreSQL (NFR-05), and a 100-message timing run under 50 concurrent conversations (NFR-01/13). Report average first text reply, p50 and p95, and at least 95% within 30s as specified. Proposed image pilot thresholds: top-three recall ≥85% on known products and false acceptance ≤5% on unrelated photos, with sample size and confidence bounds reported; similarity score alone cannot confirm an order. For voice later, separately score amounts and names. Stratify quality, latency and model cost by language and modality. Bangla-speaking reviewers rate naturalness, clarity, ambiguity and switching. Review failures locally, add regression fixtures, and keep the holdout stable.

## 7. Directory and delivery blueprint

Proposed only. Rails services under `app/services/plugent/assistant/`, `providers/`, `channels/`, and `commerce/`; persistence models under `app/models/plugent/`; workers under `app/jobs/plugent/`; Owner routes under `app/controllers/api/v1/accounts/plugent/`; screens under the existing Vue Plugent route folder. Use ordinary Rails migrations and scoped schema helpers. Put service/request specs in their normal Rails locations and synthetic external-model test cases under `spec/evals/plugent/`. Keep staging credentials outside source. Keep CE internals and notices.

| Ticket and dependencies | Lead | Observable exit |
| --- | --- | --- |
| P2-01 contract and cases | C/D, B reviews | Two-shop frozen text set, schema, decision log |
| P2-02 exact/lexical retrieval after 01 | B/C | Active knowledge and visible SKU query, stale and foreign results excluded |
| P2-03 adapter and renderer after 01/02 | C | Synthetic model reply, usage and deterministic fallback |
| P2-05a text Test Chat after 03 | D | Owner-only draft preview, explicit publish, reply source panel and no live effects; first local slice |
| P2-04 photo after 02 and media approval | C/B with D | Known, similar and unrelated photos scored against labelled fixtures |
| P2-05b cards/media after 04; P2-06 integrated review | D, then A | Desktop and 360px demo, fallback and quota evidence, measured cost/latency |
| P3-01 manual channel staging | A | Approved credentials and one manual round trip |
| P3-02 verified inbound and event state after 01 | B/C | Signed inbox-scoped delivery, duplicate/restart proof |
| P3-03 integration after 02 and P2-03; P3-04 takeover before enabling live automation | C/D | Pending reply invalidated by staff; window/unknown-send policy tested |
| P3-05 connecting guide after 01; P3-06 release after all P3 | D/A | Owner connect, all three channels and tested recovery |
| P4-01 commerce rules after P3 foundations; P4-02 transactions after 01 | A/B/C | Signed checkout/booking rules, exactly-one commit and restore rehearsal |
| P4-03 confirmation and P4-04 receipts after 02; P4-05 dashboard after 02 | C/D | Requote, COD order, booking request, matching receipt and status history |
| P4-06 pilot after 03–05 | A + team | Two businesses, incident controls, acceptance checks and staged rollback |

## 8. Decisions and risks

1. Approve the thin Rails/REST approach, text-only first slice and scorecard before choosing dependencies. Treat provider model IDs as configuration under the existing provider-neutral SRS, unless the team wants a frozen named baseline.
2. Approve synthetic data only on free services. Before pilot, choose acceptable paid data terms, retention/deletion rules and monthly/shop/customer budget. Confirm response cost target is model-only or fully loaded.
3. Approve bounded recent context and deterministic fact rendering. Approve how to resolve competing knowledge entries and whether out-of-hours queries should answer routine facts under the shop’s policy.
4. Approve photo consent, index and labelled pilot set. Propose an SRS addendum only if chat voice notes or image receipts become required at a named phase. Keep courier integrations and virtual try-on outside v1.
5. Freeze checkout confirmation, stock reservation, cancellation/restock and booking rules in P4-01. Before Phase 3 rollout, A verifies per-channel approvals, media delivery, messaging window and unclear-delivery procedures.

Main risks are unmeasured Bangla/Banglish quality, unit-cost spikes from retries or media, photo false matches and privacy, concurrent staff/AI sends, and Meta approval or delivery ambiguity. Provider account quotas, deployed pgvector behavior, local-language performance, real merchant volume and outbound acknowledgement guarantees still need validation. No live API calls were made. Research used vendor docs, package registries, the competitor’s public site, local commerce references and the Plugent checkout within the stated source boundaries.
