# Channel-neutral assistant foundation

**Status:** Proposed architecture and implementation plan; its new capabilities are not marked as implemented.  
**Baseline reviewed:** `naim/beta-planning-implementation` at `6b61d8e`, 2026-12-21.  
**Purpose:** Build one shop assistant that answers buyers autonomously from approved shop facts, remembers accepted conversation context, and works through Test Chat and future channel adapters. Owner publication approves shop facts; it is not an approval step for every AI reply.

For technology selection, source-backed guardrail hypotheses and the spec-driven implementation contract, use the companion [spec-driven architecture](SPEC_DRIVEN_ASSISTANT_ARCHITECTURE.md) and its [assistant specifications](specs/assistant/README.md). This foundation remains the detailed feature and rollout plan.

## 1. Scope and evidence

This plan covers durable conversational context, contextual query rewriting, stronger retrieval/RAG, response caching, and provider prompt caching. The common turn contract makes these capabilities independent of message transport. It also defines the answer policy, human handoff, and operational boundary needed for a channel-neutral foundation. This is a design and implementation plan, not a claim of deployed capability.

| Current source-backed behavior | Limit the plan must address |
|---|---|
| [ConversationMemory](../PlugentBrain/app/services/plugent/assistant/conversation_memory.rb) keeps a 30-minute, 12-entry Redis preview window; [SessionContext](../PlugentBrain/app/services/plugent/assistant/agent/session_context.rb) carries selected IDs, cart, locality and language. [PromptBuilder](../PlugentBrain/app/services/plugent/assistant/agent/prompt_builder.rb) passes recent buyer messages and references, excluding old assistant claims. | [TestChat.vue](../PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/TestChat.vue) drops its session on page exit. There is no durable buyer memory shared with live channels. |
| [SearchCatalogue](../PlugentBrain/app/services/plugent/assistant/tools/search_catalogue.rb) and [SearchShopKnowledge](../PlugentBrain/app/services/plugent/assistant/tools/search_shop_knowledge.rb) retrieve current published records using structured filters and lexical SQL matching. | No Plugent text-knowledge embedding or hybrid semantic ranker. Bounded scans and truncated knowledge bodies can miss a relevant condition or exception. Existing `pgvector` use for photos is a separate, locally disabled feature. |
| [TextMatching](../PlugentBrain/app/services/plugent/assistant/tools/text_matching.rb) normalizes Unicode and Bangla digits; the agent reads accepted context. | No dedicated, validated canonical-question contract. Search equivalence and answer-cache equivalence are currently undefined. |
| [OpenaiCompatible](../PlugentBrain/app/services/plugent/assistant/openai_compatible.rb) and [Gemini](../PlugentBrain/app/services/plugent/assistant/gemini.rb) send model requests and record input/output usage. | No application response cache, cache-hit accounting, or verified provider-specific prompt-cache behavior. Groq documents automatic prefix caching for supported models, but a cache hit is not guaranteed; see [Groq prompt caching](https://console.groq.com/docs/prompt-caching). Do not assume Torve support. |
| [PublicationChange](../PlugentBrain/app/services/plugent/publication_change.rb), [AssistantContext](../PlugentBrain/app/services/plugent/assistant_context.rb), [EvidenceRechecker](../PlugentBrain/app/services/plugent/assistant/agent/evidence_rechecker.rb), and [PreviewTurnJob](../PlugentBrain/app/jobs/plugent/preview_turn_job.rb) limit assistant reads to approved facts and protect preview acceptance. | `AssistantContext` admits only `test_chat`. Preview Redis atomicity does not make PostgreSQL validation and an external send one transaction. |

Related requirements already exist in [SYSTEM.md](SYSTEM.md), [ROADMAP.md](ROADMAP.md), and the [agent upgrade plan](true-agentic-upgrade-plan-by-orion.md), especially B09, B12, B14, B19–B20, B27–B28 and B39. Those documents contain proposed or historical work as well as current behavior; check the source and tests again before implementing a step.

### Operating rule: AI answers first

The normal path is **understand the buyer, read current approved facts, answer, and send automatically**. The Owner publishes shop facts through B09. Software then checks each proposed seller claim against those facts and the current turn. This check is automatic; the Owner does not review routine replies. The model chooses useful reads and writes natural buyer-facing wording within tool, time and spend limits. The exact quote tool calculates money. Neither model self-confidence nor search similarity alone proves a shop fact.

| Outcome | When to use it | Buyer-facing behavior |
|---|---|---|
| `answer` | The requested shop facts or useful recommendation are supported now. | Send the answer automatically. No Owner task. |
| `answer_with_question` | A useful part is supported, while one buyer preference or input would improve the rest. | Give the supported part now; ask one focused follow-up. No Owner task. |
| `clarify` | Item, variant, quantity, competing delivery areas, or another essential buyer choice is genuinely unresolved. | Ask the buyer to choose. Do not guess or involve the Owner just to resolve a buyer choice. |
| `handoff` | Relevant approved facts remain missing or contradictory after bounded reads and only the Owner can resolve them; a buyer asks for a person; or a real human-only shop action is requested. | Give supported information, name the unresolved part, and create a human task only if that workflow is available. Never invent contact details or say the Owner was contacted before a real handoff exists. |
| `decline` | The request is unrelated, nonsensical, abusive, unsafe, or outside the assistant's scope. | Give a brief appropriate boundary or safe general reply. Do not fill the Owner queue. Preserve existing safety and emergency behavior. |
| `suppress` | The turn is stale, cancelled, taken over, unauthorized, or its evidence is no longer current. | Do not send an AI message or advance accepted shopping memory. |

Examples: a verified price or stock lookup is `answer`. “Suggest a birthday gift” from ten eligible products is also `answer`: compare public features, give a few reasoned suggestions and optionally ask about budget or recipient afterward. A missing optional preference must not block useful suggestions. “Two of that one to Dhaka” uses accepted selection plus explicit quantity and current calculator references; if the area is missing, give only a verified subtotal and ask for the area. Conflicting areas require `clarify`. A product fact absent from all relevant approved sources may require `handoff`. A random unrelated question gets a boundary, not a handoff. On provider timeout, use a fully verified local recovery when available; otherwise acknowledge the temporary failure and let the buyer retry. An outage alone does not create an Owner task.

For recommendations, the model may make subjective choices but must state their public basis. Product identity, variant, price, availability, delivery, material, policy, budget fit and quote claims require current evidence or exact calculator output. A missing property of one candidate should not discard other supported candidates. General conversational wording needs no artificial product citation. The [B10–B15 and B20–B24 cases](true-agentic-upgrade-plan-by-orion.md) remain relevant when changing the response contract.

**How the server decides whether to send:** resolve the intended item and any necessary buyer choice; check the source belongs to this shop and is published, applicable and current; run exact quote calculation where money is involved; verify the model's seller claims and the winning turn; then enqueue the reply. If wording fails verification while the evidence is sufficient, allow one bounded repair. If evidence supports only part of the request, send that part with a question or a clear limitation. If the missing answer is an Owner fact, use a real handoff or honestly offer one. Record reason codes so a model's declared confidence cannot bypass these checks. A data-quality task for the Owner is separate from a buyer handoff and must not block an otherwise supported answer.

Score fictional cases as answerable, partly answerable, needing a buyer choice, needing an Owner, or out of scope. Track supported answers, useful partial answers, unnecessary questions, needless handoffs, false certainty, and missed handoffs separately. An implementation fails the usefulness gate when ordinary product questions or grounded gift recommendations are sent to a human unnecessarily.

## 2. Target boundary

```mermaid
flowchart LR
    CH[Channel adapter or Owner Test Chat] --> IN[Authenticated inbound event]
    IN --> TURN[Durable ordered turn and deduplication]
    TURN --> RES[Accepted context and canonical question]
    RES --> RET[Published retrieval: structured data plus knowledge]
    RET --> AG[Agent and provider tools]
    AG --> VER[Quote and evidence verification]
    VER --> ACC[Accepted state and delivery outbox]
    ACC --> CH
```

**Core input:** an immutable `IncomingTurn` with `account_id`, `channel`, `channel_account_id`/inbox, external conversation and event IDs, sender reference, original text, received time, and an authenticated transport receipt. The adapter supplies identity; model output never chooses a tenant, channel, buyer, or conversation ID. Test Chat uses a recording adapter with the same core turn semantics but no public send.

**Core output:** a versioned `TurnDecision` containing the outcome from the autonomous policy above, buyer-visible text, verified evidence references where a seller claim is made, publication/policy versions, accepted context delta, and an optional delivery intent. The core never sends a message itself. For an eligible answer the adapter submits the verified decision through the outbox automatically; the Owner does not approve routine replies. Adapters render within channel constraints and send only after automatic current owner/takeover and evidence checks pass.

Keep this core in `PlugentBrain` initially. Extract a separate service only after real interface, deployment, and failure evidence justifies the extra boundary. Keep Chatwoot account/inbox/contact/conversation lifecycle at the edge; keep Plugent shop facts, quote arithmetic, provider dispatch, evidence validation, accepted state, and cache decisions in the core. Preserve `gate1_runtime` read restrictions and the separate publisher identity. No web or worker process may publish snapshots.

### Durable turn and delivery contract

Add versioned tables under `plugent` for channel conversation identity, ordered turns, accepted state, and delivery outbox. Proposed minimal fields:

- Conversation: `(account_id, channel, channel_account_id, external_conversation_id)` unique; active/waiting/taken-over status, epoch, last accepted sequence, retention policy, and current policy generation.
- Turn: unique `(account_id, channel, channel_account_id, external_event_id)` plus input digest, sequence, status, claim/epoch, publication version, accepted decision reference, and failure category. Keep raw buyer text only where the channel's retention policy permits it.
- Accepted state: versioned selected item/variant IDs, bounded cart IDs and quantities, locality, language, preferences, pending question, and evidence dependencies. Previous price, stock, fee, or model instruction is never authority.
- Outbox: one idempotent delivery intent per accepted turn, destination reference, payload digest, status, attempt count, provider receipt, and reconciliation state. External delivery cannot be made atomic with PostgreSQL: on ambiguous send results reconcile before retry; do not promise exactly-once visibility without a channel guarantee.

Use PostgreSQL transactions and row locks to order turns and commit the accepted decision, pending shopping delta and outbox intent together. Promote the shopping delta and displayed choices only on a confirmed recording/provider receipt. S02 defines newer-input supersession, unknown-send reconciliation and epoch fencing; do not hold database locks over network calls. Immediately before sending, recheck takeover, account/channel enablement, publication evidence, and expiry. A takeover or source change after dispatch cannot recall an externally accepted message; record that race rather than claiming an atomic external send. A cancelled, stale, rejected, or suppressed proposal never advances accepted shopping context. Keep preview Redis state separate during migration, and prove parity before using the durable path for Test Chat. Coordinate schema timestamps, versioned `db/plugent` helpers, fresh load, upgrades, RLS, and restricted grants with the schema owner.

## 3. Feature A: conversational context and memory

### Implementation

1. Reuse Chatwoot conversation/message IDs only as authenticated transport references. Resolve them to Plugent's tenant-scoped conversation identity. A website adapter may have a different transport store but must supply the same identity contract.
2. Move the accepted-state source of truth for buyer conversations to PostgreSQL; Redis may cache a versioned projection but cannot be the sole durable copy. Migrate Owner Test Chat only after the new acceptance and replay path passes the existing preview checks.
3. Build the next prompt from bounded recent accepted buyer turns plus a compact, structured state. If an assistant utterance is needed to resolve “the second one,” rehydrate only its verified choice/reference and current safe label. Do not replay an expired commercial claim as proof.
4. Keep a bounded summary only for stable buyer preferences or unresolved questions. Every summary carries source turn IDs, tenant, version, and a clear invalidation rule; it cannot invent or preserve price, stock, policy, or a contact promise. Delete or expire it with the conversation under the configured retention rule.
5. Re-read published item, variant, policy, and fee on each relevant follow-up. Changing location updates the fee; changing quantity recalculates the quote; switching product clears dependent selections while retaining unrelated preferences.
6. Expose an Owner-visible conversation status, human takeover/resume control, and reason when a continuation was reset. A normal grounded answer needs no Owner review. Keep Platform Admin diagnostics aggregate and free of buyer prose.

### Acceptance

- Same buyer: “AB-1 price?” then “দুইটা ঢাকায় মোট?” resolves AB-1 and calculates a fresh total. A different buyer or shop with the same words sees none of that state.
- Page refresh, worker restart, duplicate inbound event, and Redis loss do not silently change the winning durable state. A stale worker cannot advance memory or send.
- A hidden product, expired policy, changed stock, language switch, and corrected destination preserve only still-valid context. “The other one” after an ambiguous comparison asks a useful question.
- Owner takeover suppresses unsent AI output. No invented owner contact details or automatic follow-up. English and Bangla narrow-screen UI and API denial are verified.
- An ordinary verified price, availability, or product recommendation creates an automatic delivery intent and no human task. A missing optional preference does not block an otherwise useful recommendation.

## 4. Feature B: contextual query rewriting

### Implementation

Define a versioned `CanonicalQuestion` as a **retrieval hint**, not as a replacement for the buyer's original text:

```json
{
  "intent": "price|stock|quote|policy|comparison|recommendation|other|unresolved",
  "subject": { "item_id": null, "variant_id": null, "sku": null },
  "constraints": { "quantity": null, "locality": null, "options": {}, "negated": [] },
  "context_turn_ids": [],
  "unresolved": [],
  "original_text": "..."
}
```

Start with Unicode/digit normalization, shop aliases, explicit identifiers, and accepted selection. Optional model-assisted rewrite can run behind a flag only if offline comparisons show better recall than this baseline. Bind every extracted constraint to an original span or accepted context reference; reject an unsupported addition or dropped negation. If the subject, unit, variant, quantity, or competing areas remain ambiguous, mark `unresolved` and ask, rather than collapsing different questions. Never let a rewritten string authorize a quote or a cache hit by itself.

Use a broad canonical form for search expansion and a stricter equivalence decision for response caching. “AB-1 দাম?”, “AB-1 price?” and “AB-1 er dam koto?” may share a price intent. “ওটার দাম?” requires the conversation's selected item. “AB-1 two units to Dhaka total?” is a different quote request. Keep the raw text in the turn for audit and the buyer's language in the reply.

### Acceptance

- Four paraphrases across English, Bangla and Banglish retrieve the same supported item; numeric SKU, leading zero, and punctuation are preserved.
- Negation, alternative products, variant colour/size, quantity, budget, two delivery areas, and mid-message corrections never disappear.
- Run an offline fictional development regression split by shop and intent. Report rewrite extraction accuracy, retrieval recall@K, unnecessary clarifications, wrong-equivalence rate, latency and provider calls. Zero critical wrong subject/quantity/area cases is the gate.

## 5. Feature C: hybrid retrieval and RAG

### Implementation

1. Keep exact SKU, structured variant filters, current price/stock, quote calculation, and applicable delivery/policy precedence in PostgreSQL tools. A vector candidate may suggest what to read; it cannot prove a seller claim or set a fee.
2. For eligible knowledge/FAQ and descriptive text, compare the existing lexical search with a hybrid candidate stage: lexical matches plus embeddings, merged and optionally reranked. Partition by `account_id`; filter to published, active, nonprivate content and item/category/variant applicability before supplying any candidate to the agent. Use a versioned embedding model and a source ID/revision on each chunk.
3. Index from the **published snapshot**, never from draft tables. An asynchronous index is a derived cache: after publish, edit, withdrawal, expiry, or deletion, a candidate is usable only if its source and revision still pass a current scoped database read. If indexing lags, use the verified lexical route or report uncertainty.
4. Chunk long policies along semantic boundaries while preserving conditions, exceptions, validity dates, scope and exact source offsets. Retrieve all applicable competing rules before asserting a policy. A top-K snippet alone cannot prove the absence of a condition or that a whole policy is covered.
5. Keep existing evidence handles and the final `EvidenceRechecker`. No retrieved text, model paraphrase, or cached result can bypass publication and stale-turn checks. Maintain the local photo exclusion separately.

### Acceptance

- Measure recall@K and answer support on fictional development regression shops in English, Bangla and Banglish; compare against the current lexical baseline at the same K and scope. Record false positives and incomplete coverage, not just similarity scores.
- The hybrid candidate stage improves an identified miss without reducing exact SKU/variant accuracy. A private draft, withdrawn alias, expired FAQ, conflicting return exception, and same SKU in another shop never appear in model-visible evidence.
- A birthday-gift request retrieves the eligible catalogue, proposes grounded options, and answers without Owner intervention. If one option lacks a requested attribute, retain the supported options and state the uncertainty.
- Exercise a publish/index race, disabled index, model/version migration, and index replay after restore. No stale embedding can authorize an answer.

## 6. Feature D: response caching

This is **answer reuse**, distinct from provider prompt caching. Introduce it after the canonical-question and evidence contracts are stable.

### Implementation

- First allow only context-free, deterministic answers with a complete current proof, such as one shop's published opening hours or a fixed FAQ. Do not cache “that one,” personalized cart/quote, stock-sensitive, conditional policy, handoff, uncertainty about an incomplete search, or a reply dependent on human takeover.
- Build a server-generated key from account, audience/channel rendering contract, canonical intent and all arguments, language, publication/policy revision, response contract version and publication generation. Store evidence dependencies with the value, so lookup does not require first recreating the answer. Tenant scope and current permission check happen **before** lookup. No global cache keyed only by question text.
- Store a verified decision template and source identities/revisions (never replay old turn handles), not arbitrary model prose as permanent authority. On a hit recheck source visibility, revision, applicability and expiry, then render. TTL is no longer than the earliest source expiry; publication or withdrawal invalidates the version. Cap size and retention, and delete tenant entries with shop data.
- Count hit, miss, stale rejection, avoided model/tool calls and latency without logging buyer prose. Use an opt-in flag and a safe bypass path. Do not count a cache hit as a model dispatch or charge it as one.

### Acceptance

- Two buyers in one shop asking equivalent context-free questions can receive the same verified answer without a second provider call. A buyer in another shop, language, variant, locality, or prior selection cannot inherit it.
- Editing, withdrawing, expiring or privatizing the source blocks the old answer immediately, including a race during lookup. Wrong cache keys fail closed; disabling Redis does not change factual correctness.
- Show actual hit rate and avoided latency on fictional repeated questions. Keep cold and warm quality identical.

## 7. Feature E: provider prompt caching

This reuses repeated **input prefixes inside a provider**; the model still produces a new reply. It does not replace response caching, memory, or retrieval.

### Implementation

1. Version the stable system instructions, tool definitions, and output contract. Put those unchanged sections first; put shop-specific facts, accepted context, current tool results and buyer text later. Do not freeze old seller facts into a reusable prefix merely to increase hits.
2. Extend provider usage parsing to record cached input tokens when the selected provider actually reports them. Groq documents automatic prefix caching on supported models and `usage.prompt_tokens_details.cached_tokens`; the current adapter records prompt tokens but not cached tokens. Gemini and any Torve route need their **exact selected API/model response** inspected before adding a parser. Do not infer cache support from OpenAI-compatible syntax alone.
3. Keep conservative pre-dispatch budget reservations. Settle actual cost with verified provider pricing/usage; a missing cache field is zero or unknown, never an assumed discount. Avoid high-cardinality prompt text in logs.
4. Compare byte-identical repeated prefixes offline through scripted transports. Only a separately authorized fictional provider test may measure real cache hits, cost and latency. Keep provider keys private.

### Acceptance

- Prompt/template change invalidates the versioned prefix. Dynamic shop or buyer text never leaks across accounts through application state.
- Cached-token telemetry, hit ratio, p50/p95 latency and settled cost are correct for provider responses with, without and with malformed cache metadata. A cache miss leaves the answer and budget controls correct.

## 8. Ordered implementation and gates

| Phase | Deliverable and dependency | Exit evidence |
|---|---|---|
| F0 — baseline | Freeze fictional multi-shop, multilingual, recommendation, correction, stale-price and interrupted-turn cases; inventory current API, RLS, publication, spend and channel paths. No schema change. | Named failures, source revision, baseline answer and handoff rates, recall@K, p50/p95, cost bounds, and checked existing tests. |
| F1 — core contract | `IncomingTurn`, `CanonicalQuestion`, `TurnDecision`, autonomous outcome policy, read-only tool boundary, recording transport, and versioned fixtures. Keep Owner Test Chat behavior as control. | API rejection, tenant isolation, current evidence and quote parity; routine grounded answers and recommendations pass without a human step; no external send. |
| F2 — durable continuity | PostgreSQL ordered turns/state/outbox, retention, replay, takeover and Test Chat migration behind a flag. Depends on F1 and schema-owner review. | Fresh/upgrade/restore and restricted-grant tests, two-worker races, accepted-only state and Owner UI checks. |
| F3 — rewrite and retrieval | Validated rewrite, then lexical-vs-hybrid knowledge experiment. Can start on accepted preview fixtures after F1; durable channel integration needs F2. Hybrid remains an optional experiment against B09 snapshots. | Fictional development regression multilingual recall@K and wrong-equivalence results; no private/stale candidate reaches model. Promote hybrid only if measured benefit. |
| F4 — caching | Response cache after F3 strict equivalence and F1 evidence; no hybrid dependency. Provider prompt-cache telemetry can proceed independently. | Same-shop hits, cross-shop misses, instant source invalidation, real cached-token measurement only when authorized. |
| F5 — channel readiness | Mock Messenger, WhatsApp and website adapters against the same F1/F2 core with optional retrieval/cache improvements; then integrate one real channel under separate authorization. | Equivalent authenticated events produce the same autonomous answer or justified handoff, with dedupe, takeover, retry/reconcile, deletion, rollback, channel-specific rendering and no unauthorized sends. |

Run the focused specs and `node scripts/local.cjs test` in disposable offline data as each phase lands; use `tools/agent` for scripted comparison and `tools/preflight` for gates. Verify English/Bangla narrow screens and the Owner or Platform Admin experience for each user-facing change. Record actual failures and distinguish implementation, local proof, provider evaluation, customer readiness and channel activation. Live providers, real customers, public exposure and independent holdouts require their own later authorization; this plan grants none.

## 9. Revision 2 decisions and implementation prerequisites

The [S01–S06 specifications](specs/assistant/README.md) and [shared contracts and gates](specs/assistant/CONTRACTS_AND_GATES.md) now define ordering, pending-versus-delivered memory, cache eligibility, model/server schema mapping, local retention defaults, evaluation denominators and rollback. See the [planning audit](specs/assistant/PLANNING_AUDIT.md) for corrected gaps. Those decisions supersede earlier illustrative contracts in this proposal; existing runtime and B09 restrictions remain authoritative until their implementation passes tests.

Before coding a slice, assign the contract/schema/UI contributor roles, materialize its fictional case designs as executable fixtures and record the baseline. Before a real pilot, supply measured traffic/record sizes, a deployment-specific RPO/RTO and backup/retention policy, provider/model terms and channel capabilities. No live result or independent acceptance is implied by these documents. Feature branches start from updated `dev-next`; this design branch preserves its existing purpose.
