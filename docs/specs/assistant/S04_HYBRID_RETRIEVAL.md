# S04 — Published hybrid text retrieval

**Status:** Proposed experiment, revision 2, 2026-12-21. Baseline `6b61d8e`. Owner: retrieval contributor; index schema/grants owned by database contributor. Depends on S03 coverage and full-source contract, B09 publication and S01 evidence checking. No embedding provider/model selected or spend authorized.

## Data and index lifecycle

Keep exact SKU, price, stock, whole-variant filters and quote reads in existing Postgres tools. Semantic search retrieves candidates for descriptive products and knowledge. Use existing pgvector infrastructure with a separate text index; photo matching stays disabled. Small-shop control reads the eligible catalogue directly; a ten-product shop does not need a vector call for every recommendation.

Proposed derived rows: `account_id`, source type/ID/revision, publication generation, scope item/category/variant, source offsets, parent ID, chunk digest, language, validity, embedding model/dimension/version and index generation. Composite tenant foreign keys, row policies and restricted grants apply. Do not log/store generated context as an approved seller fact. Chunk by headings and keep applicable condition/exception references attached. Store source offsets so the full reader can prove meaning; duplicated overlapping chunks must deduplicate by source and span.

The publisher records a durable revision event in its publication transaction; a separate narrowly granted index worker consumes it idempotently. It can read published sources and write derived text rows, never publish snapshots or read drafts. Alternatively a revision reconciler can seed missing events; choose one event contract in the migration PR. A change, expiry, hide, delete or shop disable makes old source revisions unusable immediately through authoritative reads even if vector cleanup lags. Rebuild into generation N+1, compare source counts/digests, then atomically switch active generation; retain N for bounded rollback only while its facts remain current. Deletion tombstones prevent restore/rebuild resurrection.

## Serving and failure policy

Tenant and publication filters apply before any candidate leaves retrieval; current scoped source re-read is mandatory. Lexical exact matching remains primary for identifiers. Candidate union uses rank fusion initially (e.g. reciprocal rank with fixed versioned parameter); benchmark it against lexical-only and vector-only controls. Start with bounded 20 candidates per leg, deduplicate, return up to five verified knowledge candidates; these are experimental defaults, not a complete-policy guarantee. Fetch parent/competing applicable sources for policy assertions. If a filter/approximate index underfills, use bounded scoped exact search or lexical fallback; never widen to foreign shops to fill K.

Choose a multilingual embedding by fictional English/Bangla/Banglish recall, dimension/storage, local feasibility and declared license/cost. Pin model and preprocessing versions; dimensions cannot mix. Test optional reranker/contextualized chunks separately so gains and costs are attributable. No graph/late-chunking/HyDE dependency. Embedding/index failure uses current lexical tools and truthful coverage, not an automatic human task. Set index backlog and failed-source counters; Owner sees “search index updating” with current published facts still accessible.

## Acceptance and rollout

| ID | Case | Required result |
|---|---|---|
| S04-01 | Synonym miss in lexical baseline and exact SKU counterexample | Recover synonym without reducing exact ID accuracy; new hybrid tool specs |
| S04-02 | Same SKU/source ID in two shops; private draft; withdrawn source | No foreign/private candidate in model input; existing tool isolation specs extended |
| S04-03 | Publish during embed, expire during lookup, delete during rebuild | Reject stale candidate, lexical fallback, no resurrection |
| S04-04 | Model/version/dimension switch, queue replay, worker crash and restore | Idempotent build, validated active generation, runtime denied publisher privileges |
| S04-05 | Long contradictory policy and incomplete top-K | Full applicable source resolution or honest partial gap |
| S04-06 | Small catalogue gift request and vector outage | Useful grounded suggestion through existing structured reads, no unnecessary vector dependency |

Add a fictional corpus manifest under `tools/agent` recording gold source IDs and applicability; shared gates require recall and answer-support evidence for each language. Schema upgrades/fresh load/grants and Owner narrow-screen status tests precede any flag promotion. Disable hybrid to roll back; derived rows remain nonauthoritative and can be rebuilt under the index worker. Provider evaluation is a separate gate.
