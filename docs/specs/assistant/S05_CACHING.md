# S05 — Response reuse and prompt-cache accounting

**Status:** Partial offline implementation, revision 2, 2026-12-21. OpenAI-compatible cached-input metadata has scripted range checks; response reuse, provider discount pricing and the remaining S05 cases are pending. See [execution status](IMPLEMENTATION_STATUS.md). Baseline `6b61d8e`. Owner: engine/reliability contributor. Response cache depends on S01 current proof and S03 strict equivalence; it does **not** require S04 vector retrieval. Read [shared gates](CONTRACTS_AND_GATES.md).

## Response cache

Initial eligible class: one shop's published context-free fixed FAQ/opening-hours answer with complete applicable source proof. Exclude mutable stock, personalized price/quote, recommendations, buyer preferences, conditional policies, incomplete searches, failure/referral and handoff. Normal AI generation remains available for excluded questions.

Normalize explicit intent, subject and all arguments before lookup. A rewrite/similarity score alone cannot authorize reuse. Key includes account, public audience, language, response/policy/template version, canonical argument digest and publication generation. Index evidence dependencies separately from lookup key: a new question must be able to construct the key without first reproducing the answer. On a hit read stored source IDs/revisions and recheck current visibility, conditions, expiry and authority; on a miss retrieve/generate normally and store only an accepted reusable template without buyer IDs/text. No pending context delta, tool handle or turn-specific evidence ref may be replayed; mint fresh current-turn proof after revalidation.

Experimental TTL cap is 15 minutes or earlier source expiry, with bounded per-shop entries and eviction. Publication generation in the key makes earlier values unreachable immediately; best-effort invalidation removes storage. Recheck again at final acceptance/send. The cache cannot close the unavoidable external send race described in S02. Tenant deletion removes cache namespace; key collisions include a stored canonical fingerprint check. Suppress stampedes using a short best-effort fill lease; if Redis/lease fails, generate within existing admission limits. Never wait indefinitely or replay an unverified stale answer.

## Provider prompt cache and budget

Keep stable instructions/tool definitions before dynamic text when the adapter supports it. Parse cached input tokens only from the selected provider's documented response shape; missing = unknown, malformed/out-of-range = rejected metadata. Cached input tokens cannot exceed total input tokens. Input count includes cached tokens: never subtract twice. Record token counts separately from priced cost; no reported cache use means no assumed discount. Reserve worst-case uncached cost before dispatch, settle verified usage once with existing attempt IDs, retain uncertain spend after timeout until reconciliation. A response-cache hit has zero new model attempts, not a fake zero-cost provider success.

Start at `openai_compatible.rb`, `gemini.rb`, `provider_contract.rb`, `spend_ledger.rb`, `attempt_reconciler.rb` and associated specs. Keep provider routing explicit; no silent fallback or extra provider attempt on a cache miss. Any provider-side retention setting requires exact API/model verification before live use. No credentials in specs, cache entries, UI or logs.

## Acceptance

| ID | Case | Expected / tests to implement |
|---|---|---|
| S05-01 | Two buyers, same eligible FAQ; different shop/language | One reusable result and avoided second dispatch; strict scope separation; new response cache specs |
| S05-02 | “that one”, quote, changing stock and recommendation | Cache bypass; normal verified answer |
| S05-03 | Source withdrawal/edit/expiry during hit | Reject old template; final source recheck still runs |
| S05-04 | Redis down, simultaneous fills, hash fingerprint mismatch | Bypass safely; bounded generation; no stale leak |
| S05-05 | Cached-token missing/negative/greater than input, timeout, duplicate settlement | Correct usage classification, conservative reservation and once-only settlement; provider/ledger specs |
| S05-06 | Delete/restore a shop, old stored turn handles | No resurrected cache value or foreign/expired ref |

Owner sees answer source and whether reused; Platform Admin sees hits, stale rejection, avoided calls and usage/cost with unknown clearly marked. Shared gates compare cold/warm quality identically. Rollback disables reads/writes to response cache and usage discount parsing, retaining conservative accounting. No real provider cache hit or saving is claimed from scripted fixtures.


[S07 token efficiency](S07_TOKEN_EFFICIENCY.md) covers prompt/context/tool projection, repeated attempts and output/reasoning budgets. Cached input remains part of total input; cache discounts alone do not prove lower logical token usage.
