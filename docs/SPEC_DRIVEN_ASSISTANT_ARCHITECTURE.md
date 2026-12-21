# Spec-driven assistant architecture

**Status:** Proposed design and implementation specification, reviewed against `naim/beta-planning-implementation` at `6b61d8e` on 2026-12-21. Nothing here activates a buyer channel or claims that a proposed feature is implemented.  
**Owner of truth:** [System map](SYSTEM.md) for current behavior; [foundation plan](CHANNEL_NEUTRAL_ASSISTANT_FOUNDATION.md) for durable turns, memory, caching and channel rollout; [B01–B39 upgrade plan](true-agentic-upgrade-plan-by-orion.md) for existing engine constraints and comparison cases. Source and tests win when a document has drifted.

## 1. Product contract

For each accepted buyer turn, the assistant should understand the question in context, inspect applicable Owner-published data, give the useful supported answer automatically, and ask the buyer only for a choice needed to finish. A birthday-gift request should receive grounded options even if the buyer omitted an optional budget. A verified price, stock state or quote should not wait for manual approval. Handoff is for a genuinely unresolved Owner fact, an explicit human request or a human-only action. Irrelevant input receives a polite boundary. On a provider failure, use an already verified recovery or a retry message; do not report that a person was contacted unless a handoff actually occurred.

**Hard invariants:** authenticate the channel and tenant before reads; only current approved public facts may support shop claims; never infer exact price, stock, fee or policy from a vector candidate; calculate money with the quote tool; preserve B09 publication, valid variant identity, buyer quantities, tenant isolation, read-only runtime grants, source recheck and accepted-turn atomicity. A cancelled, stale or taken-over turn cannot advance memory or send. These invariants remain even when a reply contract becomes more expressive.

**Quality goals:** maximize complete supported answers and useful partial answers; reduce needless clarification and handoff; preserve natural English, Bangla and Banglish. Measure those outcomes against fictional, fictional development regression journeys before tuning a gate. No exact latency, traffic or quality target is assumed without a measured baseline and product decision.

## 2. Current constraints that may suppress useful answers

These are source observations and **hypotheses to test**, not proof that every failed answer is a guardrail false positive.

| Boundary observed in source | Possible missed answer | Change to evaluate without weakening the hard invariants |
|---|---|---|
| [TerminalPlan](../PlugentBrain/app/services/plugent/assistant/agent/terminal_plan.rb) asks for separate fact-reference blocks and screens free prose; its `UNSAFE_PROSE` excludes numerals and its grounded path allows at most three catalogue items. [SYSTEM](SYSTEM.md) records that full semantic verification remains roadmap work. | A correct, natural multi-claim sentence or a broader comparison can be rejected or flattened into blocks. The three-item display cap can also hide a useful alternative. | Compare the existing protected contract with the planned full model-written reply on identical evidence. Reuse B21 statement/occurrence/ref bindings, typed claim meanings and per-claim evidence verification before allowing free-form seller claims. Keep a bounded shortlist, but choose its size by an evaluated UX rule rather than a universal parser limit. |
| [GeneralAnswer](../PlugentBrain/app/services/plugent/assistant/agent/general_answer.rb) uses English, Bangla and Banglish word patterns to distinguish general from seller requests; [DirectReplyBoundary](../PlugentBrain/app/services/plugent/assistant/agent/direct_reply_boundary.rb) screens seller-like wording. | Unseen phrases can be classified as commerce or unsupported even when the model could answer safely. | Classify the **requested operation and claim type** with an explicit `unresolved` state; keep deterministic checks for claims and abuse. Evaluate false positives by language before relaxing any pattern. |
| [RecommendationEvaluator](../PlugentBrain/app/services/plugent/assistant/agent/recommendation_evaluator.rb) limits compared products to three and its `eligible_fit?` requires a fixed price and `in_stock`. | A buyer asking for gift ideas can miss a useful product with an unknown stock state or a price requiring confirmation, even when a qualified suggestion would help. | Separate candidate eligibility from assertion eligibility. Suggest a product from published descriptive facts with a clear availability or price limitation; never claim a known fit for a hard budget or delivery promise without proof. Test ranking and buyer utility. |
| [SearchShopKnowledge](../PlugentBrain/app/services/plugent/assistant/tools/search_shop_knowledge.rb) uses lexical scoring, returns at most five entries, scans at most 100, and truncates each body at 800 characters. [SearchCatalogue](../PlugentBrain/app/services/plugent/assistant/tools/search_catalogue.rb) scans at most 200 and returns at most ten. | A relevant synonym, late policy exception or long condition can be missed; incomplete coverage then causes uncertainty. | Record the retrieval miss and coverage state. Keep exact structured filters, then test scoped hybrid candidates and an on-demand full source read. Never treat a top-K snippet as complete policy proof. |
| [Limits](../PlugentBrain/app/services/plugent/assistant/agent/limits.rb) defaults to four model rounds, six tool calls, 4 KiB per tool result and 60 seconds per turn; [Orchestrator](../PlugentBrain/app/services/plugent/assistant/agent/orchestrator.rb) falls back when the limit or deadline is reached. | A multi-topic request can exhaust dependent reads before the model has a final-answer round. | Budget by dependent read batches, prefetch only authorized likely facts within the same dispatch, and reserve a terminal/repair slot. Measure added latency and calls. Keep finite caps and a safe partial result. |
| [ConversationMemory](../PlugentBrain/app/services/plugent/assistant/conversation_memory.rb) is a 30-minute/12-message Redis preview window; [PromptBuilder](../PlugentBrain/app/services/plugent/assistant/agent/prompt_builder.rb) replays recent buyer text but excludes old assistant prose. [AssistantContext](../PlugentBrain/app/services/plugent/assistant_context.rb) allows only `test_chat`. | Follow-ups after a restart or real channel handoff have no durable buyer state; an ordinal reference needs a trusted record of what was actually shown. | Persist only accepted selections, displayed choices and bounded preferences by tenant/conversation. Rehydrate old reply references as IDs and current labels, never as old price authority. Use the channel-neutral turn contract from the foundation plan. |
| [Orchestrator](../PlugentBrain/app/services/plugent/assistant/agent/orchestrator.rb) and [SafetyPolicy](../PlugentBrain/app/services/plugent/assistant/agent/safety_policy.rb) can return a generic Owner referral after invalid output or provider failure. | A temporary outage can look like a seller-data gap or needless human handoff. | Distinguish `retrieval_gap`, `buyer_ambiguity`, `verification_reject`, `provider_failure`, `budget_exhausted` and `human_required`. Only the last or a genuine Owner-resolvable gap may create a handoff intent. Preserve existing explicit-human, complaint, payment-proof and emergency safeguards. |

For every rejected or uncertain fictional turn, record the **first blocking stage**, available evidence, expected useful answer, and whether a repair would have made it safe. Do not log provider prose or buyer text in aggregate diagnostics. Fix the first proven bottleneck, rerun the same fixtures, then compare completeness, unsupported claims, unnecessary handoffs, latency and provider calls. Do not disable a broad guard until its replacement has passed adversarial cases.

## 3. Storage decisions

| Option from the question | Decision for Plugent | Why and when to revisit |
|---|---|---|
| Relational: PostgreSQL / MySQL | **Use existing PostgreSQL.** | Source of truth for tenants, published facts, durable accepted turns, quote inputs, outbox and evidence revisions. No MySQL migration benefit is shown. |
| NoSQL: MongoDB / DynamoDB / Firestore | **Do not add now.** | A second transactional truth store complicates tenant policy, publication and replay. Revisit only after a measured access pattern cannot be served reasonably by Postgres. |
| Vector: pgvector / Pinecone / Weaviate | **Experiment with text embeddings in existing pgvector.** | The repo already has pgvector for a separate photo feature; text knowledge needs its own versioned, shop-scoped index. Keep vectors as candidate retrieval, not fact authority. Consider a managed vector store only if measured scale or operations justify a second system. |
| Object: S3 / R2 / GCS | **Use the existing Active Storage abstraction for approved uploads.** | Production config currently defaults to local storage and defines S3-compatible services. Choose a durable object backend per deployment and restore it with Postgres; store source IDs/revisions with extracted text. No R2-specific migration is required for the assistant design. |
| Warehouse: BigQuery / Snowflake / DuckDB | **No serving dependency.** | Aggregate privacy-safe evaluation and cost metrics offline first; DuckDB can be useful for local analysis if volume warrants. A warehouse is a later analytics decision, never a source for live price or stock. |
| Lakehouse: Delta / Iceberg / Hudi | **Defer.** | No measured event or training-data volume requires it. |
| Graph: Neo4j / ArangoDB | **Defer.** | Variant, item, category and policy relationships fit relational joins today. Introduce graph storage only if a real multi-hop query beats simpler indexed joins. |
| Cache/KV: Redis / Memcached | **Use existing Redis for disposable projections and bounded response cache.** | PostgreSQL owns accepted conversation state. Cache lookup must be tenant-scoped and revalidate published source revisions. Redis loss may reduce speed, never change factual correctness. |

The same database can provide relational filters, PostgreSQL text search and pgvector candidate similarity; [PostgreSQL full-text search](https://www.postgresql.org/docs/current/textsearch.html) and [pgvector](https://github.com/pgvector/pgvector) document those primitives. Their existence does not prove a particular ranking configuration will work for Bangla/Banglish; evaluate it on Plugent's own fictional corpus.

## 4. Insights and retrieval choices

### AI, ML and non-AI

| Technique | Decision |
|---|---|
| LLM inference / RAG | **Core:** understand requests, choose reads, compose a natural reply; verify shop claims outside the model. |
| Rule engine / heuristics | **Core, narrowly:** authorization, publication, exact quote arithmetic, applicability, safety and accepted-turn checks. Avoid phrase-by-phrase business-answer templates. |
| Statistical analysis | **Core for evaluation:** answer completeness, factual error, handoff, retrieval recall, latency and provider usage by intent/language/shop. Use bounded, privacy-safe labels. |
| Anomaly detection | **Later:** start with deterministic alerts for repeated failures, rate spikes, stale-index rejection and cross-tenant denial. Train a detector only if labeled volume warrants it. |
| Clustering / segmentation | **Later offline:** group missed intents or retrieval failures to improve specs; never use a cluster label as authority for a buyer claim. |
| Classical ML or deep learning training | **Defer custom models.** Use a provider or locally approved embedding/reranking model only after a measured retrieval baseline and operating cost comparison. |
| Forecasting | **Outside this answer foundation.** Sales forecasting may be a separate product spec; it must not invent availability or delivery commitments. |

### Retrieval and RAG selection

| Technique from the question | Decision and role |
|---|---|
| Naive chunk + embed + retrieve | **Baseline experiment only** for descriptive knowledge; not sufficient for exact SKU, price, stock or conditional policy. |
| Vector database | **Yes, conditionally:** text index in pgvector if offline recall and cost beat the lexical control. |
| Contextual RAG | **Experiment later:** prepend source title, shop scope, topic and applicability to a chunk; compare with plain chunks. Generated context is untrusted and cannot change conditions. |
| Variable / semantic chunking | **Yes for long knowledge:** keep a condition, exception and validity scope together; retain source offsets and full-source read. |
| Late chunking | **Defer** until a long-document corpus shows a specific failure that semantic chunks cannot solve. |
| Graph RAG and knowledge graph | **Defer** until real multi-hop seller questions require it. |
| Hybrid keyword + vector | **Preferred experiment:** union exact/lexical and semantic candidates, deduplicate and rank, then re-read current published records. Exact SKU and structured variant filters take precedence. |
| Reranker | **Optional next experiment** when candidate recall is adequate but top results are poor; measure added latency and price. |
| Agentic / multi-step retrieval | **Keep and improve existing tool use:** one read can lead to details, scoped policy and quote; bounded read batches and coverage decide when to stop. |
| Self-RAG | **Defer as a named extra model loop.** Use the existing external evidence verifier and targeted repair before paying for self-reflection. |
| Corrective RAG | **Targeted experiment:** when first retrieval has low coverage, try a broader lexical query or validated rewrite and full-source read within the turn budget; record the miss. |
| Query rewriting / HyDE | **Validated contextual rewriting yes; HyDE no initially.** Preserve SKU, negation, variant, quantity and destination. A hypothetical answer is too risky as the default query for exact commerce facts. |

The list is not a score to maximize. For this product, exact structured reads, hybrid candidate retrieval and current-source verification matter more than stacking twelve RAG names. [Anthropic's contextual retrieval write-up](https://www.anthropic.com/research/contextual-retrieval) motivates an experiment, but its reported benchmark is not evidence of Plugent gains.

## 5. Shared runtime boundary

```mermaid
flowchart LR
    C[Messenger / WhatsApp / website / Test Chat adapter] --> I[Authenticated and deduplicated IncomingTurn]
    I --> S[Accepted conversation state]
    S --> Q[Intent, constraints and validated rewrite]
    Q --> R[Exact SQL + scoped lexical/semantic candidates]
    R --> A[Bounded agent and tools]
    A --> V[Claim, quote, policy and stale-turn verifier]
    V --> D[Answer / question / handoff / decline / suppress]
    D --> O[Accepted state and delivery outbox]
    O --> C
```

`IncomingTurn` has authenticated account, channel, inbox, external conversation/event and sender identifiers, text and receipt. The model cannot set any of these. `RetrievalResult` distinguishes candidate IDs from verified facts and reports `coverage_complete`, truncation and applicable scope. `Claim` uses the existing B21 statement/occurrence/ref binding or protected block, with server-resolved source revision, subject/variant and condition; do not add a competing span protocol. `TurnDecision` records outcome, buyer text, accepted context delta, evidence dependencies and delivery intent. The server rechecks publication and takeover at acceptance and immediately before send. S02 separates accepted decisions/pending shopping deltas from confirmed delivered choices; unknown sends pause dependent output. Outbox delivery is retryable and reconciled; do not claim exactly-once visibility without a channel guarantee. Full field and transaction proposals remain in the [foundation plan](CHANNEL_NEUTRAL_ASSISTANT_FOUNDATION.md).

The answerability decision has five independent questions: **Does the request require a seller claim? Is the subject resolved? Are relevant published sources complete and applicable? Are exact calculations verified? Can the proposed sentence be proved?** A recommendation can be useful even when one optional preference or candidate property is unknown. The outcome is `answer`, `answer_with_question`, `clarify`, `handoff`, `decline` or `suppress`, with a typed reason. Human handoff is an actual transport/workflow state; an Owner-facing data correction task is separate.

## 6. How AI-driven spec implementation works

Each feature starts from a versioned spec under [`docs/specs/assistant/`](specs/assistant/README.md). An AI implementer must read `AGENTS.md`, the current [system map](SYSTEM.md), the relevant [roadmap](ROADMAP.md) row and this architecture; inspect the named code and tests; then implement one spec on an updated `dev-next` feature branch. A spec contains:

1. **Status, source revision, owner and decision history.** Mark `proposed`, `in progress`, `locally verified`, `pilot verified` or `released` with evidence. Do not call a proposal shipped.
2. **Buyer outcome and examples.** Include ordinary, partial, ambiguous, irrelevant, hard-stop and provider-failure cases in English, Bangla and Banglish.
3. **Inputs/outputs and state transition.** Define schemas, tenant identity, accepted-turn semantics, source revision, error codes, timeout and replay behavior before writing consumers.
4. **Hard invariants and allowed trade-offs.** Say which facts need proof, which wording remains model-led, and where a bounded uncertainty is acceptable.
5. **Source map and migration.** List files, owners, migrations, versioned `db/plugent` helpers and flags. Keep schema and UI changes separately reviewable.
6. **Executable acceptance.** Pair every `MUST` with at least one offline fictional fixture and a named test or harness case; include negative tests for cross-shop reads, stale publication, cancelled turns and needless handoff.
7. **Measurement and release.** Record control-versus-candidate results, p50/p95 latency, provider calls, unsupported claims, partial-answer quality, rollback and an Owner or Platform Admin visible check. Live provider/customer checks remain separately authorized.

Use the [spec template](specs/assistant/TEMPLATE.md); start with [S01 answerability](specs/assistant/S01_ANSWERABILITY.md). Proposed order: S01 answer policy and claim verifier; S02 durable accepted conversation/outbox; S03 contextual rewrite and retrieval coverage; S04 hybrid text retrieval; S05 two caches and usage accounting; S06 channel adapters. S02 schema ownership and publication dependencies must be agreed before migration. S03 can develop on current accepted preview fixtures; provider usage parsing is independent; S04 and response caching are optional for S06 correctness. Shared contracts, evaluation and operational defaults are normative in [the supplement](specs/assistant/CONTRACTS_AND_GATES.md). No AI agent may silently expand its spec to a new channel, publish facts or spend on a provider.

Implementation loop: write/update the spec and fixtures, freeze expected outcomes, implement behind a disabled server flag, run focused tests and `node scripts/local.cjs test` on disposable offline data, inspect regressions by first blocking stage, show Owner/Platform UI and API denials, update the spec's evidence and the four repo entry documents, then review integration. A score improvement on one fixture is insufficient if exact quotes, tenant separation or stale-turn behavior regress.

## 7. Scale and operational decisions still needed

The traffic, shop count, catalogue size, knowledge volume, retention period and availability target have not been supplied or measured. Before choosing an external vector store, warehouse, sharding or a production SLA, record daily buyer turns, peak concurrency, published items/chunks per shop, average tool reads, expected embedding bytes, retention days and acceptable p95 response time. Estimate peak turn rate from measured daily turns and observed peak factor; estimate storage from retained turns/chunks × actual record size × retention. Load-test the chosen database/index path with fictional multi-shop data and preserve tenant isolation under concurrent workers.

The previous 6/10 checklist was a qualitative planning heuristic, not a validated measurement. Revision 2 supplies a [synthetic capacity worksheet and operational gates](specs/assistant/CONTRACTS_AND_GATES.md), plus [S02–S06 specs](specs/assistant/README.md). Actual traffic/storage, deployment redundancy, RPO/RTO and live failure/restore evidence remain unmeasured. Report those explicit gaps instead of using a score to imply readiness. No production capacity or availability claim is made.

## 8. Delivery order

| Gate | Outcome | Required evidence |
|---|---|
| G0 baseline | Label why current fictional turns fail or defer. | Same fixed corpus across current protected and candidate reply contracts; failures split into retrieval, reasoning, verifier, budget, outage and real human need. |
| G1 answerability | AI answers supported product, quote and recommendation requests autonomously. | S01 fixtures; no new unsupported seller claim, false cross-shop answer, stale price, needless handoff or unnecessary buyer question. |
| G2 continuity | Accepted state survives restart, duplication and channel mock replay. | S02 fresh/upgrade/restore, restricted grants, two-worker and Owner takeover tests. |
| G3 retrieval | Rewrite and scoped hybrid experiment recover measured misses. | S03–S04 fictional regression recall@K and answer support by language; exact SKU and condition accuracy do not regress. |
| G4 efficiency | Cache only verified equivalent answers and report provider cached tokens when available. | S05 same-shop hit/cross-shop miss, publication invalidation and budget accounting tests. |
| G5 transport | Same core decision through three mock adapters; one real channel only after separate authorization. | S06 dedupe, retry/reconcile, takeover, language/rendering, deletion, rollback and no unauthorized send. |

Keep implementation results, local proof, live provider behavior and customer readiness as distinct statuses. The current branch is for design; feature implementation starts from updated `dev-next` and targets it with focused PRs.


Revision 2 corrections and pending proof are tracked in the [planning audit](specs/assistant/PLANNING_AUDIT.md). Case tables describe intended acceptance; executable fixtures and passing implementation evidence do not yet exist for these new specs.


[S07 token efficiency](specs/assistant/S07_TOKEN_EFFICIENCY.md) adds an independent optimization track on the existing preview: measure section/attempt usage, reduce duplicate prompt/context/tool data, and retain the same quality and hard-invariant gates. S07 does not add a new service or a requirement to run another model on each turn.
