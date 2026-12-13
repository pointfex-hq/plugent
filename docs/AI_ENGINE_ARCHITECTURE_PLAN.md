# Plugent AI engine architecture plan

> Historical design draft. The current agent supports multiple tool calls. [Current status and evidence](team/STATUS.md#start-here)

Review draft · 9 December 2026 · Team Pointfex
Baseline: `pramit/phase1-catalogue` at `81e4de841b16420a8cb4af7c0ef3b1f9600b35cb` and Main SRS v1.3 (7 December 2026). Phase 1 is implemented and locally tested. Team release acceptance remains separate. The independent Gate 1 run later passed and Go was recorded at `cbdff1f`. This document records the original detailed design proposals. Follow the [canonical architecture](team/ARCHITECTURE_OVERVIEW.md) for current boundaries and rollout, and [team status](team/STATUS.md) for verified evidence.

For current implementation, follow the [Phase 2 Interpreter contract](team/ARCHITECTURE_OVERVIEW.md#interpreter-contract). Put the current rules behind that interface first, then evaluate an optional model for typed actions on difficult language. The existing wording adapter is separate.

## 1. Recommendation and Phase 1 handoff

Build a thin Rails workflow with a replaceable Gemini REST adapter, PostgreSQL as the durable source of truth, and Sidekiq for slow work. Start with **Owner Test Chat for two synthetic shops**. Answer exact SKU, price, variant, stock and FAQ questions in Bangla, Banglish and English, handle one scoped follow-up and admit missing answers. Use lexical retrieval and a fake provider for most automated tests. After approval, validate the real model with synthetic data. Owner previews use a separate session and sink, so they cannot send channel messages or create orders. Add low-confidence photo retrieval next. Leave voice, real channel sends and transactions for their respective approvals.

| Already in checkout | Reuse and remaining work |
| --- | --- |
| Native Account and the human workspace routes under `/api/v1/accounts/:account_id/plugent` | Keep native identities and Owner/Staff roles. Use existing human membership checks for Test Chat. Add a separate narrowly scoped job identity derived from a verified native inbox/conversation mapping for Phase 3. |
| `CatalogueItem`, `CatalogueVariant`, `CatalogueImage` | Reuse the persisted catalogue and BDT decimal helpers. The assistant needs a projection restricted to visible, available records and approved fields. Recheck status, variant, inventory and revision before rendering answers. Account-scoped authenticated private catalogue media needs a separate approved channel delivery path. |
| `SetupProfile`, `BusinessSetting`, `KnowledgeEntry`, `ImportPreview` | Reuse saved language, tone, delivery fee and active knowledge. A preview import is never a source. Use current saved settings for Test Chat, record which source revisions it used, and define how conflicting policies are handled. Draft editing and publication workflows are LATER. Never feed raw Owner instructions authority over security or commerce. |
| `ShopContext` and forced row-level security | Existing context verifies human account membership and sets transaction-local context. Add a scoped service entry point, with a restricted runtime role and positive/negative job tests. Each lookup uses a short transaction. Release it before provider calls. Never reuse a human actor ID as a service identity. |
| `vector` in schema | The extension is declared and the local PostgreSQL setup uses pgvector. Photo embeddings and versioned exact retrieval are implemented for local Test Chat. Verify extension support, privileges, retrieval performance and restore on the target host. Follow the [photo plan](team/P2-04_PHOTO_PLAN.md). |

Local anchors: [routes, lines 59–70](../PlugentBrain/config/routes.rb#L59), [models](../PlugentBrain/app/models/plugent), [ShopContext, lines 8–46](../PlugentBrain/app/services/plugent/shop_context.rb#L8), [catalogue RLS, lines 56 onward](../PlugentBrain/db/plugent/catalogue_schema_v1.rb#L56), [schema, line 19](../PlugentBrain/db/schema.rb#L19), [local evidence](../plan/evidence/phase1-progress.md), [SRS](<../plan/Plugent Main SRS by Team Pointfex.md>), [Phase 2](../plan/02-ai-product-discovery.md), [Phase 3](../plan/03-meta-inbox-handoff.md), [Phase 4](../plan/04-orders-pilot.md), [voice/deployment](../plan/08-ai-voice-and-deployment.md).

### Owner Test Chat and reply details

Use the shop’s currently saved settings and active knowledge. Test Chat is Owner-only and uses an isolated session and message sink. Capture the source revisions used by each turn, and ignore replies from a previous shop or session. Owners edit settings and knowledge through existing Phase 1 screens. In-chat draft editing, differences, reset and publish controls are LATER.

Keep the collapsible **What this reply used** panel. Populate it from validated run records. Show the product, variant, FAQ or saved policy actually used, and short explanations such as **Exact SKU match**, **Asked for a size**, **Couldn’t verify stock**, or **Would hand off**. Identify a missing source or failed lookup explicitly. Scope links to the current shop and Owner. Keep prompts, private reasoning, raw tool payloads, media links and credentials out of the panel.

Exit test: change and save a delivery fee in Phase 1 settings, then verify the next Test Chat turn uses that recorded amount and identifies the saved source. An unknown SKU displays a safe fallback. Staff and foreign accounts are denied, late responses cannot cross shops, and Test Chat sends no live message and creates no order.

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

Compare `gemini-3.1-flash-lite` as the primary with `claude-haiku-5-5` as an evaluation-only text/image challenger. Google documents multimodal input at the selected endpoint. Anthropic’s official Claude API table confirms Haiku 5.5 pricing at $0.10/M input and $0.50/M output for prompts up to 100,000 tokens. Above that threshold, rates are $0.50/M input and $2.50/M output. Claude is an optional comparison only. Neither provider capability proves local language quality. Compare the same frozen Bangla, English and Banglish fixtures, including script switching, numbers and mixed spelling, and measure latency and tool adherence. Production fallback is a verified local response, a clarification or handoff. Keep the Claude adapter out of the first implementation. Use `gemini-embedding-2` for the optional image/text index after evidence shows it beats exact and lexical lookup. Do not enable external web grounding or general browsing tools.

Use synthetic data on free prototype accounts. Review paid service terms, usage logging, retention, deletion and regional access before any customer data leaves Plugent. Confirm account-specific limits using official plan details during onboarding. Set conservative local budgets independently of advertised provider quotas.

### Estimated provider cost per completed reply

Bangladesh Bank 9 December 2026 WAR was ৳124.61/USD. Gemini 3.1 Flash-Lite inputs cost $0.25/M text/image tokens and $0.50/M audio tokens. Output is $1.50/M, including thinking tokens. Formula: sum USD model and embedding cost times 124.61. No prompt-caching discount or hosted search assumed. Lookup in the existing database has no per-call provider fee. Token volumes are illustrative and include any billed thinking in output.

| Scenario | Assumption | Estimated BDT |
| --- | --- | --- |
| Exact SKU, local response | No provider request | ৳0.000 model cost |
| Typical short text | 2,000 input + 200 billed output | ৳0.100 |
| Typical text | 3,000 input + 200 billed output | ৳0.131 |
| Upper typical text | 4,000 input + 200 billed output | ৳0.162 |
| Long text | 4,000 input + 400 billed output | ৳0.199 |
| Two typical calls | Twice 3,000 input + 200 billed output | ৳0.262 |
| Two long calls | Twice 4,000 input + 400 billed output | ৳0.399 |
| Photo, later | 2,000 text + 500 image + 250 billed output, plus one image embedding | ৳0.140 |
| Short voice note, later | 2,000 text + 750 audio input + 250 billed output | ৳0.156 |

Plan for 2,000–4,000 input tokens including instructions, retrieved facts and bounded history. Start Gemini 3.1 Flash-Lite at its lowest documented thinking level, **minimal**, and cap output. Thinking tokens count toward billed output. Measure real input, visible output, thinking, and attempts during Phase 2 before approving a production budget. One ordinary call lands around 10–16 paisa with 200 billed output tokens, and a longer answer reaches about 20 paisa. A model-driven loop or billed retry can exceed the model-only 5–20 paisa target. Allocate hosting, storage, FX, tax and messaging separately. At the illustrative ৳1,000/month for 10,000 replies, hosting adds ৳0.10 per reply. Use free accounts with synthetic data only. [Gemini thinking levels](https://ai.google.dev/gemini-api/docs/thinking)

Sources checked 9 December 2026: [Google pricing](https://aistudio.google.com/docs/pricing) · [Gemini API documentation](https://ai.google.dev/gemini-api/docs) · [Gemini terms](https://ai.google.dev/gemini-api/terms) · [RubyLLM registry](https://rubygems.org/gems/ruby_llm) · [Raix registry](https://rubygems.org/gems/raix) · [Anthropic registry](https://rubygems.org/gems/anthropic/versions/2.18.0) · [Haiku 5.5 capabilities and pricing](https://platform.claude.com/docs/en/models/haiku-5-5/overview) · [Anthropic data handling](https://platform.claude.com/docs/en/manage-your-data) · [Bangladesh Bank](https://www.bb.org.bd/en/index.php/econdata/exchangerate) · [WhatsApp pricing](https://whatsappbusiness.com/products/platform-pricing/)

## 4. Pipeline, failure behavior and latency

| Stage | Placement, proposed p95 budget | Contract and failure behavior |
| --- | --- | --- |
| Verify and persist inbound | Rails request, 0.3s | Verify provider signature against raw body, resolve owned inbox/conversation, persist durable event with a unique provider/account/delivery key. Ack only after durable storage. Duplicate ack without scheduling another logical turn. Test Chat validates Owner session and writes separate preview events. No model work. |
| Queue and coalesce | Sidekiq, 2.5s including ~1s debounce | Enqueue by persisted ID and reconcile missed enqueues. Use a short burst window with a cap. Process by local sequence and source occurrence time with stable ties. Late or duplicate events never reopen a closed draft or advance the window backwards. Preserve ordered inputs, no lock held while waiting. |
| Normalize and guard | Worker, 0.2s | Preserve original language and normalize Bengali digits/known identifiers without altering meaning. Load consent, quota reservation, current handoff generation, disabled state and eligible platform window. Hours inform policy and handoff, with shop-approved after-hours behavior. Safety heuristics may flag content, and every tool still gets authorized independently. |
| Route and retrieve | Worker, 0.5s text | Rails fetches the exact SKU, FAQ and eligible catalogue rows before generation. Use lexical matching for less direct queries. Fetch active knowledge and visible item/variant rows under verified account context and select a bounded fact bundle. Memory is last selected item IDs and bounded recent turns, with live reauthorization. Explicit UI action/structured confirm takes a deterministic route. No general URLs, SQL or cross-tenant retrieval. |
| Draft answer | Worker, 5.0s | Use zero calls for deterministic replies or one structured Gemini call with the retrieved facts and minimal thinking. No model-triggered tool loop in this slice. If the call fails or the facts are insufficient, respond locally, clarify, or flag a handoff. Set a short connection timeout and total deadline. Honor retry hints and use circuit-breaker for recurring failures. No external search, sending or writes. |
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

### Bangladesh cases for the matrix and frozen evaluation set

Use synthetic fixtures for each row in the matrix below and record the expected outcome, stage, and reason code. In the ten-day slice simulate later channel and checkout events without connecting Meta or creating real orders.

| Input | Expected behavior | Enforced by |
| --- | --- | --- |
| bKash or Nagad screenshot or transaction ID | Route to a person for review. Never mark paid, ask for a PIN, or include the identifier in logs. COD remains the supported v1 flow. | Attachment and payment intent guard |
| “Price?” on a story, post or ad | Use verified referral metadata from the connected inbox to resolve an eligible product. If absent or ambiguous, ask which product. | Future channel adapter and catalogue lookup |
| Bangladeshi phone and delivery address | Normalize supported local/international mobile input, reject invalid numbers, and ask for missing address details such as thana/upazila or area when required. Keep address data scoped. | Future Phase 4 input validator |
| Stickers, likes, location pins and unreadable attachments | Use an allowlisted response or handoff for unsupported input. A reaction alone does not start a sales reply. Never infer delivery zone from an unverified pin. | Inbound normalizer and media guard |
| Inside versus outside Dhaka fee | Use both saved zone fees when available and the flat fee otherwise. Require a verified DNCC/DSCC or outside zone before quoting a zoned fee. See the P2-01 contract. | Settings lookup and deterministic renderer |
| Abusive input or bursts from one customer | Enforce counters per account and conversation/customer with a separate shop budget. Suppress or return one neutral response under the configured rule. Staff takeover still applies; avoid logging abuse content. | Rate limiter and handoff guard |

## 7. Directory and delivery blueprint

Proposed only. Rails services under `app/services/plugent/assistant/`, `providers/`, `channels/`, and `commerce/`; persistence models under `app/models/plugent/`; workers under `app/jobs/plugent/`; Owner routes under `app/controllers/api/v1/accounts/plugent/`; screens under the existing Vue Plugent route folder. Use ordinary Rails migrations and scoped schema helpers. Put service/request specs in their normal Rails locations and synthetic external-model test cases under `spec/evals/plugent/`. Keep staging credentials outside source. Keep CE internals and notices.

| Ticket and dependencies | Lead | Observable exit |
| --- | --- | --- |
| P2-01 · Days 1–2 | C/D, B reviews | Freeze request/response, one-call rule, published-only Test Chat behavior and two-shop fixture. Exit: reviewed cases include the Bangladesh matrix and define expected source and fallback for each supported text flow. |
| P2-02 · Days 3–5, after P2-01 | B/C | Exit: exact SKU, FAQ and lexical catalogue queries return only active, eligible, current-shop facts. PostgreSQL checks deny foreign records and exclude hidden/archived entries. |
| P2-03 · Days 6–8, after P2-01/02 | C | Exit: synthetic fixtures prove zero/one calls, minimal thinking configuration, verified amounts, usage metrics and safe fallback on timeout or unsupported facts. Measure real synthetic token counts only after provider access is authorised. |
| P2-05a · Days 9–10, after P2-03 | D | Exit: two fictional shops use published settings, see what each reply used, and retain isolation. Verify a saved fee change, Staff denial, a safe fallback, and zero live sends or orders. |

**LATER.** P2-04 photos, P2-05b cards/media and P2-06 broader integration review follow the ten-day slice. The proposed photo starting thresholds remain 85% top-three recall and at most 5% false acceptance. Draft editing, live channel setup and takeover, zone-specific pricing, orders and bookings, voice notes, courier integrations and image receipts stay outside the ten-day scope. When Phase 4 receipts are built, start with PDF or text. The full roadmap remains in the linked phase plans.

## 8. Decisions and risks

1. Approve the thin Rails/REST approach, text-only first slice and scorecard before choosing dependencies. Treat provider model IDs as configuration under the existing provider-neutral SRS, unless the team wants a frozen named baseline.
2. Use synthetic data only on free services. The 5–20 paisa target is model-only. Before pilot, approve paid data terms, retention/deletion rules and monthly/shop/customer budget.
3. Approve bounded recent context and deterministic fact rendering. Approve how to resolve competing knowledge entries and whether out-of-hours queries should answer routine facts under the shop’s policy.
4. Approve photo consent, index and labelled pilot set. Propose an SRS addendum only if chat voice notes or image receipts become required at a named phase. Keep courier integrations and virtual try-on outside v1.
5. Freeze checkout confirmation, stock reservation, cancellation/restock and booking rules in P4-01. Before Phase 3 rollout, A verifies per-channel approvals, media delivery, messaging window and unclear-delivery procedures.

Main risks are unmeasured Bangla/Banglish quality, unit-cost spikes from retries or media, photo false matches and privacy, concurrent staff/AI sends, and Meta approval or delivery ambiguity. Provider account quotas, deployed pgvector behavior, local-language performance, real merchant volume and outbound acknowledgement guarantees still need validation. No live API calls were made. Research used vendor docs, package registries, the competitor’s public site, local commerce references and the Plugent checkout within the stated source boundaries.


[P2-01 contract and frozen evaluation](P2-01_TEST_CHAT_CONTRACT.md)
