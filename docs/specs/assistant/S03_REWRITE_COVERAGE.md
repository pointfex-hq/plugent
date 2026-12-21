# S03 — Contextual rewrite and retrieval coverage

**Status:** Partial offline implementation, revision 3, 2026-12-21. Commit `b174964` adds an opt-in full-body query through the existing bounded tool and preserves separate published conditions/exceptions. S03-04 has narrow tool/tenant/byte-bound proof. CanonicalQuestion, cursor continuation and complete S03 gates remain pending; see [execution status](IMPLEMENTATION_STATUS.md). Baseline `6b61d8e`. Owner: retrieval/engine contributor. Depends on S01 boundary; can be developed using current accepted preview fixtures while S02 is built. Durable-channel integration waits for S02. Shared [contracts and gates](CONTRACTS_AND_GATES.md) apply.

## Contract and routing

Produce `CanonicalQuestion` version 1 with `intents[]`, original text, language, subjects (item/variant IDs if resolved), explicit quantity/unit, locality, budget amount/basis/currency, positive/negative constraints, unresolved fields and provenance. Each extracted constraint stores a byte-exact original substring plus occurrence or accepted-state version/reference. The server checks the substring and evidence identity; normalized numbers are separate values. Preserve original SKU and leading zeroes. Multiple intents retain their separate subjects and conditions. Rewriting is a search hint; original buyer meaning and latest explicit correction take precedence. An unavailable rewrite leaves the lexical/structured route usable.

Start with Unicode/digit normalization, exact identifiers and shop-published aliases. Compare a model rewrite only against this baseline. Do not add a model call on every routine SKU lookup. Never infer quantity, an optional budget or a second area from an embedding. Ambiguity is relevant only if it affects the requested answer: material can be item-level without resolving an irrelevant size. `unresolved` need not prevent a useful partial reply.

`RetrievalResult` separates `candidate_ids`, `verified_records`, `coverage`, `continuation` and `failure`. Coverage is **scoped** to topic, subject/variant, time, applied filters, source generation and scan boundaries. Values: `complete`, `partial`, `unknown`, `unavailable`. A complete search for one phrase is not proof of catalogue absence. A scoped full record read may prove a positive claim while overall candidate coverage remains partial. “We do not sell X” requires a complete authoritative inventory scope, not zero vector hits.

Add cursor-based candidate continuation and a bounded full knowledge-source reader. Cursors bind shop, query/filter digest, revision and expiry; reject reuse after revision change. Read full conditions/exceptions through the same authorized dispatcher and tool limits. Related applicable rules must be checked before resolving policy; unresolved conflicts remain explicit. Do not discard the relevance check because results are nonempty.

## Integration and budget

Start at `tools/text_matching.rb`, `knowledge_search_query.rb`, `search_catalogue.rb`, `search_shop_knowledge.rb`, `get_product_details.rb`, `agent/prompt_builder.rb` and `agent/orchestrator.rb`. Extend existing business-tool and orchestrator specs. Preserve exact SQL matching and whole-variant filters. Avoid a universal prompt rewrite service before this path has measurable gains.

Keep current finite tool/time caps initially. Track dependent read batches; reserve capacity for a terminal and one permitted correction. Batch independent reads only after validating every argument and charging all reads to the same trace/budget. When coverage is insufficient, perform at most one targeted broader query or next page within remaining budget, then give supported partial/clarification/Owner uncertainty. A needed second capability requires a separate measured budget change, not hidden retries. New full-source reader has bounded bytes and explicit continuation; no silently truncated proof.

Owner diagnostics show topic, coverage and source labels, never rejected prose. Add metrics for rewrite bypass, extraction rejection, recall miss, scan cap, full-source fetch and avoided unnecessary questions.

## Acceptance

| ID | Setup | Expected result |
|---|---|---|
| S03-01 | English/Bangla/Banglish paraphrases; numeric SKU `001`, negation and corrected area | Same intended fact, no lost constraint; tool and rewrite specs |
| S03-02 | Price + warranty for different items in one message | Preserve separate intents and partial progress |
| S03-03 | “ওটার দাম” after accepted selection; no selection; unknown colour with item-level material | Resolve from accepted version, clarify only when essential |
| S03-04 | Relevant source after scan cap, exception beyond 800 chars | Continuation/full-source read recovers it; no unsupported negative or incomplete policy |
| S03-05 | Nonempty irrelevant search and stale/foreign cursor | Relevant repair or honest gap; foreign/stale cursor rejected before reads |
| S03-06 | Rewrite timeout or added quantity; no terminal round left | Bypass unsupported rewrite; preserve caps and useful verified partial |

Fixture IDs belong in `tools/agent` with integration assertions in existing tool/orchestrator specs; add tests for new reader/cursor classes beside them. Use shared paired-evaluation gates. Rollback disables rewrite/new search path and retains exact lexical control; no data rewrite is necessary.
