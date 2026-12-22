# Hybrid search and prompt caching plan

**Status** · Done on `jihad/search-and-caching` except A7, which waits for separate written approval. Not yet reviewed or merged. **Revision** · Written 2026-12-21 against `dev-next` 6b61d8e and completed the same day. Code last tested at `10f8b4c`. Line numbers refer to the first revision and will drift. **Continuing purpose** · Record of the decisions, calibration and results behind hybrid search and prompt caching, the procedure for A7, and the open items listed in `docs/ROADMAP.md`.

Paste the [master prompt](#master-prompt) at the start of every task chat. Mark a task `[x]` and add its results under it when it is done.

## Background

The Owner Test Chat assistant is a tool-calling agent. `PreviewTurnJob` calls `AgentRuntime`, which runs `Agent::Orchestrator`. Each round sends the system prompt, the buyer's recent messages and earlier tool results to the provider. The model can call six read-only tools: `list_catalogue_overview`, `search_catalogue`, `get_product_details`, `search_shop_knowledge`, `get_delivery_fee` and `calculate_quote`. `TurnEvidence` turns tool results into reference IDs. The model answers with `submit_reply` parts. `TerminalPlan` accepts only current references and screened wording, and Rails inserts the verified fact text. Default limits are 4 rounds, 6 tool calls, 20 seconds per call and 60 seconds per turn.

Search today is keyword only. `CatalogueSearchQuery` and `KnowledgeSearchQuery` match `%term%` on normalized columns: all terms first, then any term, scanning at most 200 rows. Different wording misses, for example coat and jacket, panjabi and পাঞ্জাবি, or ferot and return. The only vector use is photo matching, which is disabled. `pg_trgm` and `vector` are already enabled in `db/schema.rb`.

The assistant reads the five `plugent.live_*` snapshot tables through `Plugent::Facts`. Triggers on the seller tables bump `plugent.publication_versions` on every insert, update or delete. The answer is suppressed when that version or a source revision changes before acceptance.

## Decisions

- **Hybrid search, not GraphRAG.** Shop data is small, structured and changes often. A graph built by an LLM would add unapproved facts and stale summaries. Relationships such as accessories or bundles can later be owner-entered link tables.
- **Search stays inside the existing tools.** No separate RAG pipeline or router, because buyers mix questions such as "can I return it, and what is the total for two to Sylhet?". Results are candidates only. Facts still come through references and `get_product_details` or `calculate_quote`.
- **Hybrid order.** Exact SKU, then keyword, then spelling match (`pg_trgm`), then meaning match (`pgvector`), merged by rank.
- **Embeddings live in a separate table** keyed by record ID and revision, and that table is not in the publication-version trigger list. Writing a vector to a seller table would bump the shop version, invalidate answers and require republishing. Search joins the live row on ID and revision, so an old vector never matches new text.
- **Embed public fields only.** Never embed private fields, costs or drafts. Delete vectors when the record is deleted.
- **The text encoder runs locally** like `docker/plugent-photo`. It is off by default. Keyword search keeps working when it is off or down.
- **Prompt order for caching.** Fixed rules, then shop settings, then history, then per-turn context, then the buyer message. Use the same tool list every round where possible. Repair feedback goes last.
- **Never cache answers or tool results across turns.** Keep the spend reservation at full price and settle with the actual cached tokens.

## Step 0 · Prepare

- [x] **T0.1 Provider check.** Find in Torve's documentation whether `laguna-xs-2-1` supports prompt caching, whether it is automatic, the minimum prompt size, cache lifetime, the cached-token usage field and the cached input price. Record findings here. No live call without separate written approval.
  - **Result (2026-12-21, public pages only, no API call).** Read [pricing](https://torveai.com/pricing), [models](https://torveai.com/models), the [model page](https://torveai.com/all-api-models/model/laguna-xs-2-1), and the docs pages [index](https://torveai.com/docs), [completions](https://torveai.com/docs/completions), [responses](https://torveai.com/docs/responses), [messages](https://torveai.com/docs/messages), [rate limits](https://torveai.com/docs/rate-limits), [billing](https://torveai.com/docs/billing) and [errors](https://torveai.com/docs/errors).
  - None of them mentions prompt or prefix caching, a request flag, a minimum size, a cache lifetime, a cached-token usage field or a cached input price. No page documents the `usage` object at all. The examples show only the reply text. All six caching facts are **not stated**.
  - Model facts: provider Poolside. Chat completions, responses and messages endpoints. Context 262,144 tokens. 1,024 maximum output tokens on the Free plan. Tool calling and thinking listed as supported, JSON output unsupported, structured output unknown.
  - Pricing: listed as **Free**, included in the Free, Pro and Team plans at no extra charge. No per-token rates are published for it. The site converts at ৳128 per USD. The launcher already accepts zero rates for exactly this route (`freeLaguna` in `scripts/local.cjs`).
  - Limits are per plan, not per model. Free: 100,000 input plus output tokens a day, 10 RPM, 2 concurrent. Pro: 40 RPM, 8 concurrent. Pay As You Go: 60 RPM, 250,000 TPM, 10 concurrent. Admission checks estimated input against the daily balance.
  - **Decisions.** A2–A4 still go ahead. A stable prefix costs nothing and helps any provider with automatic prefix caching. Add no provider-specific cache flag. In A5 read the OpenAI-shaped `usage.prompt_tokens_details.cached_tokens` and record a missing field as unknown (`nil`), never as zero. In A6 make the cached rate optional and fall back to the full input rate, so a missing rate never undercharges. On the free Laguna route both rates are zero, so caching cannot change BDT spend there. The possible gains are latency and the daily token quota, and Torve does not say whether cached tokens count toward that quota. A7 has to find out empirically whether Torve returns a cached-token field at all.
- [x] **T0.2 Search evaluation set.** Write an offline RSpec under `spec/services/plugent/` so `node scripts/local.cjs test` runs it automatically.
  - Build two fictional shops sharing one SKU.
  - Write about 60 questions in English, Bangla and Banglish. Cover exact SKU, synonyms, script changes (পাঞ্জাবি, panjabi, punjabi), misspellings, paraphrased policies, and questions with no answer.
  - Call `SearchShopKnowledge` and `SearchCatalogue` directly. Measure recall@5 and the wrong top hits for no-answer questions.
  - Record the baseline here. Later tasks must not lower it.
  - **Result.** `spec/services/plugent/search_evaluation_spec.rb` reads its shops, 72 questions and baseline from `spec/fixtures/files/plugent/search_evaluation.yml`. The clothing shop and the quilt shop share SKU `NF-100`. Both are published, and the tools run under the restricted runtime role. The questions are 38 catalogue and 34 knowledge, including 12 with no answer, in English, Bangla and Banglish. One hidden item and one private entry are included as probes.
  - The spec fails if any result leaves the asking shop or exposes the hidden or private record, if a baseline hit drops out of the top five, if a no-answer question gains a result, or if recall@5 falls below the recorded floor. `PLUGENT_SEARCH_EVAL_REPORT=1` prints recall, hits, top-1 and wrong hits by tool, language and question type. Changing a baseline hit to a miss makes it fail, as intended.
  - **Baseline at 6b61d8e (keyword only).**

    | Tool | recall@5 | Hits | No-answer wrong hits |
    |---|---|---|---|
    | Catalogue | 0.547 | 17 of 32 | 1 of 6 (n03: "quilt" matches "Quilted Winter Jacket") |
    | Knowledge | 0.393 | 11 of 28 | 0 of 6 |

  - Exact SKU, keyword and the two catalogue paraphrases score 1.0. Bangla recall is 0.188 for the catalogue and 0.0 for knowledge. Catalogue synonyms score 0.333 and misspellings 0.2. Knowledge synonyms, misspellings and paraphrases score 0.0. Bangla matches only where the owner typed Bangla in the name (শাড়ি).
  - Run: focused spec 3 examples, 0 failures. Together with `business_tools_spec.rb` and `assistant_context_rls_spec.rb` (to check cleanup and isolation), 29 examples, 0 failures. RuboCop: no offenses.

## Part A · Prompt caching

The fixed prompt is about 10k characters, roughly 2.5–3k tokens: rules 3.7k, reply format 2.8k and tool schemas 3.4k. Every round resends everything before it, so rounds 2 and later gain the most.

- [x] **A1 Prefix spec.** Use a recording fake provider to capture each round's `ProviderContract::Request`. Assert that each round's messages start with the previous round's messages and that the tool list is identical.
  - It fails today because of A3 and A4. Mark the failing parts pending until those tasks land.
  - File: `spec/services/plugent/assistant/agent/orchestrator_spec.rb` or a new spec beside it.
  - **Result.** `spec/services/plugent/assistant/agent/orchestrator_prefix_spec.rb` (RuboCop requires the `orchestrator` prefix). Two examples pass today: lookup rounds (search, details, answer) resend every earlier message unchanged, and the correction runs as a third round.
  - Four are pending, each failing on its expectation: same tool list across lookup rounds (A3), same tool list in the correction round (A3), correction keeps the previous round as its prefix (A4), and two turns in one shop open with the same system message whatever the language or session (A2, added here because cross-turn reuse needs it).
  - A detail read without a price question yields only a material claim, so the scripted answers cite the first claim.
  - Run: with `orchestrator_spec.rb`, 38 examples, 0 failures, 4 pending. RuboCop: no offenses.
- [x] **A2 Prompt order.** In `agent/prompt_builder.rb`:
  - The shop name is on line 31, the detected language on line 49, session context on lines 51–55, persona on line 57 and shop guidance on line 58.
  - Move the fixed rules and `TerminalPlan::PROMPT` first, then shop name, persona and guidance. Put the language and session context in a per-turn block just before the buyer message.
  - Keep the persona's untrusted-content delimiter.
  - `gemini.rb` merges every system message into `systemInstruction`. For Gemini, put the per-turn block in the user turn as a clearly delimited server block, or leave Gemini unchanged. Check `openai_compatible.rb` and `groq.rb` accept a second system message.
  - **Result.** Messages are now: shop prompt (`FIXED_RULES` incl. `TerminalPlan::PROMPT`, then "This shop is …", persona with its delimiter, shop guidance), history, a per-turn system message (detected language, session context and its follow-up rule), buyer message. `FIXED_RULES` is identical for every shop, so the opening ~2.5k tokens can be shared even across shops.
  - `TerminalPlan` drops system messages from the history it passes to `GeneralAnswer`, so the per-turn block is never read as buyer history.
  - Providers: OpenAI-compatible and Groq send the block in place as a second system message. Gemini is left unchanged and merges it into `systemInstruction` after the fixed rules, so its fixed head still forms a stable prefix. Poolside's published Laguna XS 2.1 [chat template](https://huggingface.co/poolside/Laguna-XS-2.1/raw/main/chat_template.jinja) renders a later system message in place as `<system>…</system>` with no error branch. Whether Torve applies that template unchanged is for A7.
  - Specs updated on purpose: `agent_runtime_spec.rb` reads session context from the per-turn block (`turn_prompt`), and `test_chat_diagnostic_spec.rb` expects the new wire roles (`system user system user`, `system system user assistant tool`). `provider_contract_spec.rb` gains payload checks for all three adapters. The A1 cross-turn example is no longer pending and also checks the block's position and that the shop prompt has no language.
  - Run: `spec/services/plugent/assistant`, `spec/jobs/plugent` and `spec/requests/api/v1/accounts/plugent`, 486 examples, 0 failures, 3 pending (A3, A4). Option B scorecard 29 runs, 0 failures. RuboCop: no new offenses. `terminal_plan.rb` and two existing specs keep their earlier offenses.
- [x] **A3 Stable tool list.**
  - Today `orchestrator.rb:259–261` adds `submit_reply` only after facts exist and sends only `report_uncertainty` in the repair round.
  - Option 1: always send the full list. The server already rejects an early `submit_reply` (as `unknown_tool`) and any repair-round lookup (as `unexpected_retry_tool`). The risk is a wasted round or a lost repair.
  - Option 2: keep the repair round restricted and accept one cache miss per repair.
  - Decide with A1 and the scripted orchestrator specs. Update the assertions at `orchestrator_spec.rb:199`, `339` and `356` deliberately.
  - **Decision: Option 1 for lookup rounds, Option 2 for the correction round.** `Orchestrator#round_tools` sends the business tools, `submit_reply` and `report_uncertainty` in every lookup round. The correction round stays final-only (`submit_reply` when references exist, plus `report_uncertainty`).
  - Why the correction stays restricted: a lookup there ends as `unexpected_retry_tool` and the buyer gets a referral instead of the one correction. A small model is more likely to try a lookup, and the round is rare. Changing the tool list puts the tools block after the system text in Laguna's template, so the correction loses the cache after the fixed rules. A7 should measure how often corrections happen before reconsidering.
  - A `submit_reply` or `report_uncertainty` that cannot finish the turn (sent before current references exist, or together with other calls) is now rejected as a tool result with `invalid_final_call` and a short hint. The model can still look facts up in the next round, as with the earlier `unknown_tool` path. The rejection counts as a tool call, as before. Diagnostics drop tool error codes, so nothing changes there.
  - The assertions at `orchestrator_spec.rb:199`, `339` and `356` check correction rounds, so they stay as they are. New examples cover an early `submit_reply` followed by a read and a correct answer, and a final call sent together with a lookup. The A1 tool-list examples now assert the stable lookup list and the final-only correction.
  - Run: `spec/services/plugent/assistant`, `spec/jobs/plugent` and `spec/requests/api/v1/accounts/plugent`, 488 examples, 0 failures, 2 pending (A4 and the existing live-provider example). Option B scorecard 29 runs, 0 failures. RuboCop on `orchestrator.rb` and `orchestrator_spec.rb`: 39 offenses, down from 43, none new.
- [x] **A4 Repair feedback last.**
  - `orchestrator.rb:240` rewrites the first system message with the feedback, which breaks the whole prefix on the most expensive round.
  - Append the feedback as the last message instead. For Gemini use a user-role message, for the same reason as A2.
  - **Result.** `repair_output` sends the earlier messages unchanged and appends the feedback as a final system message. Laguna's template renders it in place after the tool responses.
  - Gemini is left unchanged, as in A2. It merges the feedback into `systemInstruction` after the fixed rules and the per-turn block, which matches the earlier wording position (end of the system text). A user-role message would mix server instructions with buyer text.
  - Because A3 keeps the correction final-only, Laguna and OpenAI-style providers still lose the cache after the system text on this round. A4 makes the messages ready if A7 shows a full tool list is safe there.
  - Specs: the A1 correction example is no longer pending and checks that exactly one message, the feedback, is appended. Two correction-round lambdas (`orchestrator_spec.rb` "allows the correction round…" and the A1 spec) now read claims from the last tool message instead of the last message.
  - Run: `spec/services/plugent/assistant`, `spec/jobs/plugent` and `spec/requests/api/v1/accounts/plugent`, 488 examples, 0 failures, 1 pending (existing live-provider example). Option B scorecard 29 runs, 0 failures. RuboCop: no new offenses.
- [x] **A5 Read cached tokens.**
  - In `openai_compatible.rb` `extract_completion_usage`, read `usage.prompt_tokens_details.cached_tokens`, or the field T0.1 found. In `gemini.rb`, read `usageMetadata.cachedContentTokenCount`. Check Groq's usage shape.
  - Add the value to the trace, then to the `PreviewDiagnostics` allowlist, then show it in the Test Chat execution trace in English and Bangla.
  - While editing the trace, add `calculate_quote` and `list_catalogue_overview` to the tool list at `TestChat.vue:244`. They currently show as "-".
  - Specs: `provider_contract_spec.rb`, `preview_diagnostics_spec.rb`, `TestChat.spec.js`.
  - **Result.** `OpenaiCompatible#extract_completion_usage` reads `usage.prompt_tokens_details.cached_tokens`, which Groq's agent path also uses through inheritance. The Groq-only `parse` is the legacy structured path and is unchanged. `Gemini#extract_gemini_usage` reads `usageMetadata.cachedContentTokenCount`.
  - `ProviderContract.cached_tokens` keeps a missing, malformed, negative or larger-than-input count as `nil`, never zero, per T0.1. It lives in the contract, not the adapter, because `ProviderAdapter` is at its class-length limit.
  - `TurnTrace` sums `cached_input_tokens` and leaves the turn total `nil` until some round reports a count. Model-round events already carry each round's usage.
  - `PreviewDiagnostics` now allowlists turn `usage` (input, output and cached counts only) and per-round `input_tokens` and `cached_input_tokens` on `model_round` events. Unreported cached tokens stay absent.
  - Test Chat's execution trace shows "Prompt tokens … · output … · reused from cache …" and one line per model round, with "not reported" / "জানানো হয়নি" when the provider sent no count, in English and Bangla. `list_catalogue_overview` and `calculate_quote` now show by name.
  - The ledger still charges full price. A6 will use the cached count.
  - Specs: OpenAI-compatible and Gemini parsing (present, absent, malformed, inconsistent), the diagnostics allowlist with markers, turn accumulation in `orchestrator_prefix_spec.rb`, and a TestChat test covering both languages and the new tool names. The Groq usage expectation in `provider_contract_spec.rb` now includes `cached_input_tokens: nil`.
  - Run: Rails (`spec/services/plugent/assistant`, `spec/jobs/plugent`, `spec/requests/api/v1/accounts/plugent`), 493 examples, 0 failures, 1 pending (existing live-provider example). Option B scorecard 29 runs, 487 assertions, 0 failures. Frontend Plugent folder 95 tests passed (`TestChat.spec.js` 23). ESLint shows the 9 earlier findings and nothing new. RuboCop on the changed Ruby files: 3 offenses, all already in `OpenaiCompatible#completion_text`, none new. The first A5 commit had 3 new offenses and its notes wrongly said none. The follow-up commit fixed them.
  - **375px check:** done with B7. The token lines wrap inside the trace in English and Bangla (see B7).
- [x] **A6 Ledger and pricing (separate DB PR).**
  - Add cached input tokens to `plugent.llm_attempt_ledgers`.
  - Add a cached input rate to the profile: `live.json`, its validation in `scripts/local.cjs`, `ops/local/live.yaml` and `llm_profile.rb`.
  - In `SpendLedger#compute_actual_micro_bdt`, charge cached tokens at the cached rate. Leave `ProviderPricing.reservation_microusd` at full price.
  - Show the daily cache-hit percentage on the Platform Admin LLM controls page.
  - **Result, database** (its own commit, for its own PR):
    - Versioned helper `db/plugent/llm_cache_usage_schema_v1.rb` and migration `20261221100000`. Timestamp and policy still need the schema owner's sign-off.
    - `llm_attempt_ledgers` gains nullable `cached_input_tokens` and `cached_input_rate_usd_per_m`. Checks: cached tokens need input tokens and stay between 0 and input tokens. The cached rate stays between 0 and the input rate.
    - `llm_platform_budgets` gains `cache_reported_input_tokens` and `cached_input_tokens` (default 0, cached never above reported).
    - New policy `llm_platform_budgets_super_admin_read`: `SELECT` only, for runtime role `super_admin` with an empty actor. Shop ledgers keep their tenant-only policies, so Platform Admin sees one platform total and no shop's rows. Grants are table-level, so `phase1-runtime.sql` needs no change.
    - `schema.rb` installs the helper last and the dumper emits it after the spend tables, which the trailer recreates without these columns.
  - **Result, pricing:**
    - `LlmProfile#cached_input_rate_usd_per_m` is optional. A profile whose cached rate is above its input rate is ineligible (`provider_pricing_unconfigured`). The rate joins the fingerprint only when set, so existing fingerprints do not change. `to_public_h` shows it.
    - The default profile reads `PLUGENT_<PROVIDER>_CACHED_INPUT_RATE_USD_PER_M` only with the matching `_RATES_MODEL`, like the other rates.
    - `live.json` gains `cachedInputUsdPerMillion` (template `null`). `scripts/local.cjs` accepts it absent, `null`, or a finite number from 0 to the input rate. So the free Laguna profile allows only 0. It is passed as `PLUGENT_CACHED_INPUT_RATE`, and `ops/local/live.yaml` maps it with an empty default.
    - The reservation is unchanged at full price. Each attempt snapshots the cached rate with the other rates.
    - Real turns reach the ledger through the adapter's attempt meta, not the profile object. `LlmProfileRegistry#build_adapter` passes the profile's cached rate to the adapter, `ProviderAdapter#attempt_meta` sends it as `cached_input_rate`, and `ReplyBudget#build_ledger_profile` keeps it. The first version missed this path, so live settlements would have stayed at full price. A spec now covers it, and a mutation that drops the rate there fails that spec.
    - `CacheUsage.check_rate!` rejects a cached rate above the input rate before reserving (`provider_pricing_unconfigured`), because a profile rebuilt from meta has not been through the eligibility check. The database check backs this up.
    - Settlement charges `input rate × (input − cached) + cached rate × cached + output rate × (output + thinking)`. A missing, malformed, negative or larger-than-input cached count, or a missing cached rate, falls back to the full input rate, so it never undercharges.
    - The arithmetic lives in `Plugent::Assistant::CacheUsage` because `SpendLedger` is at its class-length limit.
  - **Result, Platform Admin:**
    - Settlement adds each attempt that reported a cached count to today's platform window (reported input and cached input). Attempts with no count stay out, so the percentage is over reported tokens only.
    - The LLM controls page shows "Prompt cache today", the Bangladesh date, "70% of reported prompt tokens were reused from the provider cache (8,448 of 12,000)", or "No provider has reported cached prompt tokens today". A pricing note says reservation stays at full price.
    - `?locale=bn` shows the section in Bangla and sets `<html lang="bn">`. Anything else shows English.
  - **Decision, Bangla strings:** Rails I18n does not enable `bn` (`config/initializers/languages.rb`), so `I18n.with_locale(:bn)` cannot be used. Enabling it would change the whole app's language list. The strings live in `CacheUsage::COPY`, as other Plugent server text does (`ReplyTemplates`, `PreviewInput`). The rest of the page stays English as before.
  - **375px check:** the page was rendered with a fictional figure through a scratchpad probe spec (not committed), then screenshotted by local headless Chrome. The cache section wraps in English, Bangla and the Bangla empty state. A first version broke the English heading inside the date, so the date moved to its own line. The page's existing profile and audit tables are wider than 375px. That was already the case and is left alone.
  - Specs:
    - `spec/db/plugent_llm_cache_usage_spec.rb` (3), as a restricted NOBYPASSRLS role with the runtime grants. Platform Admin reads the platform totals and cannot update them. With a shop attempt present, it reads no ledger rows. With an actor set, or as an owner, it reads nothing. The check constraints reject impossible values. The migration goes down and back up with its policy.
    - `plugent_schema_foundation_spec.rb`: the dump lists the helper last.
    - `spend_ledger_cache_spec.rb` (6): full reservation with the discounted settlement; full price without a cached rate or count; the registry → adapter meta → `ReplyBudget` path used on real turns; a cached rate above the input rate rejected; impossible counts ignored; platform totals and today's 70%, with none the next day.
    - `llm_profile_registry_spec.rb` (+1): the env rate is read only for the rated model; the fingerprint without a rate equals the old canonical hash; above-input rates are ineligible.
    - `plugent_llm_controls_spec.rb` (+2): English figure, Bangla figure, empty state, unknown locale, and shop admins or signed-out visitors redirected away.
    - `scripts/local.cjs` validation: the live.json check lines were run in node against 12 fictional profiles (scratchpad, nothing started), all as expected.
  - Upgrade: a disposable database loaded from the B7 `schema.rb`, then `db:migrate`, ends with the same columns, three constraints, both platform policies and the same dump trailer as a fresh load. The database was dropped afterwards.
  - Run:
    - `spec/db`, `spec/services/plugent`, `spec/jobs/plugent`, `spec/requests/api/v1/accounts/plugent`, `spec/requests/super_admin` and `spec/configs`: 600 examples, 0 failures, 1 pending.
    - The first full run had 1 failure: the new Platform Admin example created today's platform row, and an earlier example had left one behind. That example now empties the platform window first, as the ledger specs do.
    - Scorecard: 29 runs, 487 assertions, 0 failures.
    - RuboCop: new files clean, changed files no new offenses against HEAD.
- [ ] **A7 Live measurement.** Only after separate written approval with caps. Record per-round hit rate, latency and cost in the roadmap.
  - **Prepared procedure, not run.** It uses existing views only.
    1. Get written approval that names the provider (Torve AI), the model (`laguna-xs-2-1`), the daily BDT cap, the maximum number of turns, and that only fictional shop data is sent.
    2. Start the local stack. As an Owner of a fictional shop, import the sample CSV, add fictional knowledge and publish it in **What can Plugent answer?**.
    3. Run `node scripts/local.cjs live-init`. You fill in `live.json` yourself, with `dailyBdt` set to the approved cap. The key never goes into chat, logs or Git. Then run `node scripts/local.cjs live`.
    4. In Test Chat, ask one fixed set of questions twice: single lookups, a quote that takes several rounds, and two follow-ups in the same chat so the history grows. The second pass shows whether the cache warms up.
    5. Record for each round: prompt tokens, cached tokens or "not reported" (Test Chat trace), and `duration_ms` on the `model_round` events in the turn details. Also record the Platform Admin "Prompt cache today" figure, and the shop's settled spend from Test Chat usage before and after.
    6. Run `node scripts/local.cjs offline`. In `docs/ROADMAP.md` record whether Torve reports cached tokens at all, the hit rate per round, latency and cost. Also record whether Laguna renders the per-turn system message in place (A2) and how often a correction round runs (A3).
  - Not run, because this checkout has no private live profile and the approval with caps has not been given.

## Part B · Hybrid search

- [x] **B1 Spelling match.**
  - In `KnowledgeSearchQuery#append_lexical_candidates` and `CatalogueSearchQuery#fetch`, add `pg_trgm` similarity candidates after the keyword passes, inside the same scoped relation and 200-row cap. Keep the exact SKU match first.
  - Tune the threshold with T0.2.
  - Check whether `pg_trgm` builds trigrams from Bangla letters under this database's locale. If not, Bangla relies on B4 and owner aliases.
  - Add GIN indexes on the live tables only if needed, in a DB PR.
  - **Result.** Both query classes run one spelling pass after the keyword passes, in the same scoped relation (`@base_scope` / `applicable_scope`) and the same 200-row scan budget. The pass uses `strict_word_similarity` from `pg_trgm` and keeps rows at or above `TextMatching::SIMILARITY_THRESHOLD` (0.4), most similar first. Exact SKU stays first. A candidate found only by spelling scores its similarity (below 1) in `search_catalogue` and `search_shop_knowledge`. Every keyword match scores at least 6, so spelling candidates always follow keyword matches. Helpers are in `SearchText`. `Result` carries a `similarity` map by id for B7.
  - Spelling terms must be letters only (`\p{L}\p{M}`), at least 3 long, and at most 4 per search. Numbers, sizes and codes never match by spelling. Without this rule, `901` matched an item named "… 90" at 0.4.
  - A term that already matched a keyword candidate is not spelled again. One `bool_or` aggregate over the collected rows decides this. Without it, `PanjabiIroning` matched its title by keyword and then pulled a second entry through the word "Panjabi". It also keeps "weather" from matching "leather" when "weather" already matched a description.
  - Compared text: catalogue name, category and the string `assistant_aliases`. Descriptions are left out to avoid near misses. Knowledge compares title, aliases and body. `bKash` appears only in a body.
  - **Bangla:** the test database uses UTF8 with an `en_US.utf8` ctype. `show_trgm` builds trigrams from Bangla letters, and vowel signs do not split words, so পান্জাবি matches পাঞ্জাবি (0.64). A database with the `C` ctype would give Bangla no trigrams. The new spec asserts the Bangla match, so such a database would fail it.
  - **Threshold:** in the T0.2 set, correct misspelling matches score 0.40–0.57. The closest wrong candidate for a no-answer query scores 0.21, except `n03`, which already matches by keyword. The next noise below the line is 0.33 ("paikari dam" against "Damaged or Wrong Item"). At 0.35, `sari`/`saree` (0.375) would also match, but the margin over that noise would be small, so 0.4 stays. `sari` is left to owner aliases or meaning match (B5/B6).
  - **Indexes: not needed now.** Without an index the spelling pass costs about 7 µs per row and term. Server times: 15 ms for 2,000 rows and 1 term, 46 ms for 3 terms, 143 ms for 20,000 rows and 1 term. Before the 4-term cap, 12 terms took 2.2 s. A no-match keyword scan over the same three columns takes about a third as long, so the pass scales the same way as today's search. Revisit with a GIN `gin_trgm_ops` expression index in a DB PR if shops grow beyond a few thousand live rows. The 14 s statement timeout still applies.
  - **Evaluation:** catalogue recall 0.547 → 0.641 (17 → 20 hits: c07 `punjabi`, c11 `jaket`, c26 `sandel`). Knowledge recall 0.393 → 0.429 (11 → 12: k13 `bikash number`). No baseline hit lost and no new wrong hit. The baseline in `search_evaluation.yml` is raised to match.
  - Specs: two `business_tools_spec.rb` examples cover misspelled words ranked after keyword matches, the Bangla variant, no match for hidden, foreign or private rows, and no match for numbers. A mutation that allowed digits made the number check fail.
  - Owner view: how each search matched is shown in B7.
  - Run: `spec/services/plugent` 440 examples, 0 failures, 1 pending. `spec/services/plugent/assistant`, `search_evaluation_spec.rb`, `assistant_context_rls_spec.rb`, `spec/jobs/plugent` and `spec/requests/api/v1/accounts/plugent` together: 506 examples, 0 failures, 1 pending (existing live-provider example). Option B scorecard 29 runs, 487 assertions, 0 failures. RuboCop on the changed files: 8 offenses, all already in `search_catalogue.rb` and `search_shop_knowledge.rb`, none new.
- [x] **B2 Local text encoder.**
  - Add `docker/plugent-text/` modelled on `docker/plugent-photo/`: an ONNX model with a pinned checksum, loaded from a private Docker volume, on the internal network, with an encoder test.
  - Add a Rails client modelled on `photo_encoder.rb`, with `configured?`, a short timeout and an `Unavailable` error. Use the `PLUGENT_TEXT_ENCODER_URL` environment variable, off by default.
  - Choose a small multilingual model with T0.2. For example, multilingual-e5-small needs `query:` and `passage:` prefixes. The vector size it produces sets B3's column size. Expect Banglish to stay weaker than English and Bangla.
  - **Result.** Model: `intfloat/multilingual-e5-small` (MIT, 118M parameters, **384 dimensions**), the authors' ONNX export at revision `614241f622f53c4eeff9890bdc4f31cfecc418b3`. Pinned files: `onnx/model.onnx` (fp32, 470 MB, sha256 `ca456c06…c8665`) and `onnx/tokenizer.json` (sha256 `0b44a9d7…f4c39`). The int8 file in that repository needs AVX-512 VNNI, and `model_O4` is for GPUs only. `paraphrase-multilingual-MiniLM-L12-v2` was not tried because its training languages leave out Bengali. `bge-m3` (568M) is too large for this stack.
  - `docker/plugent-text/` follows `docker/plugent-photo/`: `python:3.12-slim`, `numpy==2.5.5`, `onnxruntime==1.32.0`, `tokenizers==0.23.3`, a non-root user and a read-only root. `encoder.py` checks both digests before loading. It adds the `query: ` / `passage: ` prefixes, truncates to 256 tokens, mean pools over the attention mask and L2-normalizes. It serves `POST /embed/query` and `/embed/passage` with `{"texts": [...]}` (1–32 non-blank strings, 4,000 characters each, 128 KiB body) on port 8091. Version string: `multilingual-e5-small-ca456c06-mean-v1`. The request log is silenced, so buyer text is never logged. `compose.local.yaml` mounts an external private volume (`PLUGENT_TEXT_MODEL_VOLUME`) on the internal network and sets `PLUGENT_TEXT_ENCODER_URL` for rails and sidekiq. Without that overlay the encoder stays off.
  - To populate the volume, download the two pinned files from `https://huggingface.co/intfloat/multilingual-e5-small/resolve/<revision>/onnx/` into the volume root and check their sha256. The development volume here is `plugent_text_model_dev`.
  - `Plugent::Assistant::TextEncoder` (`app/services/plugent/assistant/text_encoder.rb`) follows `PhotoEncoder`. It provides `configured?` (`PLUGENT_TEXT_ENCODER_URL`, off by default), `query(text, timeout: 1.5)` and `passages(texts, timeout: 10)`. One time budget is split 30/20/50 across connect, write and read, so a call ends within the budget B5 passes. It pins the version and requires exactly one finite unit vector of 384 values per text. Any network, HTTP or shape failure raises `Unavailable`. Blank or oversized batches raise `ArgumentError` before any request.
  - **T0.2 with this model** (offline, in the encoder image with `--network none`; passages use public fields only):
    - Meaning match alone, top 5, no floor: catalogue recall 0.828 and knowledge 0.893, but every no-answer query returns something.
    - Scores bunch between 0.70 and 0.90. The best wrong match for a no-answer query is 0.815 for catalogue (`laptop` → Gift Wrapping) and 0.806 for knowledge.
    - A fixed floor of 0.82 adds no wrong hit. Combined with today's hits it would raise catalogue from 20 to about 23 hits and knowledge from 12 to about 18.
    - A floor of 0.78 plus a margin of 0.05 above the mean score across the shop's rows also adds no wrong hit: catalogue about 25, knowledge about 16. No-answer queries stand at most 0.041 above the mean.
    - B5 and B6 choose the rule.
    - Banglish stays weaker: `ferot dewa jabe`, `dokan kokhon khola`, `paikari dam` and `vul product pathiyeche` rank 5–9.
  - Speed on 2 CPU threads: a query takes about 5 ms inside the container and 9 ms from Rails over the internal network. About 15 ms per passage in a batch.
  - Run: `test_encoder_server.py` 6 tests OK (fake tokenizer and session, `--network none`, read-only root). `text_encoder_spec.rb` 7 examples, 0 failures. RuboCop clean. End to end on the focus stack's internal network: the Rails client got 384-d vectors from the real model. The jacket scored 0.909 and the sandal 0.816 for "something warm for cold weather", and a 1 ms budget raised `Unavailable`.
  - onnxruntime prints a telemetry warning at start-up. The encoder disables telemetry events and runs on an internal network with no egress.
- [x] **B3 Embedding table (DB PR).**
  - Create `plugent.search_embeddings` with: account, record kind (knowledge entry or catalogue item), record ID, record revision, model version, vector and content digest. Make it unique per record, revision and model.
  - Turn on forced row-level security with an owner write policy and an assistant read policy modelled on `publication_versions`. `PlugentOwnerTablesV1.secure` only accepts its listed tables, so add a new versioned helper rather than editing v1.
  - Do not add the table to `PlugentPublicationVersionSchemaV1::SOURCES`.
  - Add grants in `ops/local/phase1-runtime.sql`, and check `db/plugent/runtime_grants.sql` and `docker/postgres/init-plugent-runtime.sh`.
  - Add a migration, a versioned helper in `db/plugent/`, the `db/schema.rb` require and a schema dumper check.
  - Test a fresh load, an upgrade, a cross-shop read denial and that the runtime role cannot bypass row-level security.
  - **Result.** Separate database-only commit, so it can become its own PR. **Needs schema-owner sign-off before merge:** the migration timestamp `20261221090000` and the `indexer_write` policy below.
  - `db/plugent/search_embeddings_schema_v1.rb` creates `plugent.search_embeddings` with these columns: `id`, `account_id` (foreign key to accounts, cascade delete), `record_kind` (`knowledge_entry` or `catalogue_item`, check constraint), `record_id`, `record_revision`, `model_version`, `embedding vector(384)`, `content_digest` (64 lowercase hex characters, check constraint) and timestamps. It is unique on (account, kind, record, revision, model).
  - There is no vector index: each search reads one shop's rows, and an approximate index across shops would filter after the search. `record_id` has no foreign key because it points to either seller table. B4 removes vectors for deleted records and old revisions, and account deletion cascades.
  - Forced RLS with three policies:
    - `owner_access` is the same owner rule as `PlugentOwnerTablesV1`, copied because v1 accepts only its own tables.
    - `assistant_read` (`FOR SELECT`) is copied from `publication_versions`: runtime role `assistant`, no actor, matching account, account active and not marked for deletion.
    - **Decision, `indexer_write`:** runtime role `indexer`, no actor, matching account, account active. Indexing jobs and the reconcile cron write vectors for one shop without acting as its owner. B4's "without granting broad access" question is answered here, because the context is limited to one account and this table.
  - Not added to `PlugentPublicationVersionSchemaV1::SOURCES`, so a vector write leaves the shop version unchanged. The spec checks this.
  - Migration `20261221090000_add_plugent_search_embeddings.rb`. `db/schema.rb` gets the version bump and a require. The schema dumper emits the helper last (`emit_plugent_search_helpers`), and its spec now also expects the publication helpers. Grants: `SELECT, INSERT, UPDATE, DELETE` and sequence `USAGE` in `ops/local/phase1-runtime.sql` and `db/plugent/runtime_grants.sql`. `docker/postgres/init-plugent-runtime.sh` grants only `public` schema access, so it needs no change.
  - Specs (`spec/db/plugent_search_embeddings_spec.rb`, run as a restricted `NOBYPASSRLS` role built from `phase1-runtime.sql`):
    - forced RLS and the three policies;
    - no trigger, and the publication version is unchanged after a vector write;
    - the assistant reads only its own active shop, never writes, and sees nothing with an actor set or once the shop is suspended;
    - the indexer writes its shop, inserts nothing into another shop, and its updates and deletes there touch 0 rows;
    - owners stay in their own shop;
    - no context means no rows, and the role is neither superuser nor `BYPASSRLS`;
    - constraints reject duplicates, unknown kinds, other vector sizes and bad digests;
    - the migration runs down and back up with its policies.
  - Run: fresh `db:drop db:create db:schema:load` on a new disposable stack (the machine had rebooted), then `spec/db`, `spec/services/plugent`, `spec/jobs/plugent` and `spec/requests/api/v1/accounts/plugent`: 556 examples, 0 failures, 1 pending. Option B scorecard 29 runs, 0 failures. A schema dump from the loaded database ends with `PlugentSearchEmbeddingsSchemaV1.install(connection, force: :cascade)` at version `2026_12_21_090000`. RuboCop: new files clean. The dumper keeps its 3 earlier offenses.
- [x] **B4 Indexing.**
  - Add a job modelled on `IndexCataloguePhotoJob`, enqueued after an owner saves a knowledge entry or catalogue item. It embeds the public text at the current revision.
  - Public text means: knowledge title, body, aliases and category; item name, category, description, public custom fields, aliases and public variant options.
  - Add a reconcile cron in `config/schedule.yml` for live rows without a vector. Decide which database context it runs in without granting broad access.
  - Skip quietly when the encoder is off or down.
  - **Result.** `Plugent::SearchIndex` (`app/services/plugent/search_index.rb`) brings one shop's vectors into line with its published rows. `Plugent::SearchEmbedding` is the model (`has_neighbors :embedding, dimensions: 384`).
  - **Decision, what text:** the indexer embeds published (`live_*`) rows, not seller drafts. Search joins live rows, and a trigger can withdraw a live value (custom fields, price or stock) without bumping the revision. So a vector is kept only while its live row has the same kind, id, revision, model version **and** content digest. Only rows search can return are indexed: `visible_to_assistant` items and `eligible_for_assistant` knowledge. The scheduled-window and private filters therefore apply too.
  - Public text (`SearchIndex::PublicText`):
    - knowledge: title, aliases, category and body;
    - items: name, category, description, public template fields as "material: Cotton", values of published owner fields, string `assistant_aliases` and public variant option values.
    - Private custom fields, variant `internal_notes`, hidden items, private, inactive or expired knowledge and other shops never reach the encoder. The spec checks for markers.
  - **Decision, which database context:** reads use a read-only transaction with runtime role `assistant` (the published read policy). Writes use runtime role `indexer` (B3's single-shop policy). Neither sets an actor, and both check that the account is active and not marked for deletion. `SearchIndex::Context` mirrors `AssistantContext` and requires a top-level transaction. Jobs never act as the owner.
  - Each run removes every vector that no longer matches: deleted, hidden or changed records, old revisions and other model versions. It reuses an existing vector when only the revision changed and the text did not, as with a price edit. It embeds the rest in batches of 32, at most 256 a run. On `TextEncoder::Unavailable` it keeps what it has, still applies removals, and reports the rest as `pending` for the next run. Inserts use `insert_all` with the unique index, so repeated or concurrent runs do no harm.
  - Triggers:
    - `after_action :queue_search_index` on successful Owner writes: knowledge create and update, catalogue create, update and destroy, variants, import confirm, shop fields, and publication submit (`AnswerPreviewController#create`). The publisher consumes requests every second.
    - `IndexSearchEmbeddingsJob.enqueue` queues a shop at most once per 15 s (Redis `SET NX EX`), waits 15 s, and does nothing if Redis fails.
    - Cron `plugent_reconcile_search_embeddings_job` runs every 10 minutes (`ReconcileSearchEmbeddingsJob`) and queues one job per active account with `plugent_catalogue_started`.
    - All of these do nothing when `PLUGENT_TEXT_ENCODER_URL` is unset.
    - Known limit: vectors left over after the encoder is turned off are never read, because search needs a query vector. They are removed on the first run after it is back on, and account deletion cascades.
  - Specs:
    - `search_index_spec.rb` (6) runs as the restricted role with published fixtures and a fake encoder. It covers public text only; no shop-version bump; a no-op second run; reuse on a new revision; re-embedding on new text; removal for hidden records and old model versions; removals during an encoder outage; and per-shop isolation.
    - `index_search_embeddings_job_spec.rb` (3) and `reconcile_search_embeddings_job_spec.rb` (1) cover debounce, encoder off, Redis down, unavailable shop, and which accounts are queued.
    - `search_index_enqueue_spec.rb` (2): a successful Owner save queues the shop, a rejected save or a staff request does not, and nothing is queued with the encoder off.
  - Run: `spec/db`, `spec/services/plugent`, `spec/jobs/plugent`, `spec/requests/api/v1/accounts/plugent` and `spec/configs`: 571 examples, 0 failures, 1 pending. New files RuboCop clean.
  - The owner-visible count of entries waiting for indexing is B7.
- [x] **B5 Knowledge meaning match.**
  - In `search_shop_knowledge`, embed the buyer query before opening the read transaction. Join live rows to vectors on ID, revision and model version inside the existing applicable scope. Take the top results above a minimum similarity and merge with keyword and spelling results by rank.
  - Encoder time counts against the turn deadline. On timeout, fall back to keyword.
  - Knowledge results become policy references, so a weak match must not be returned.
  - Done when T0.2 recall improves and no-answer wrong hits do not increase.
  - **Result.** With the local encoder, knowledge recall rose from 0.429 to 0.607 (12 to 17 of 28 answerable). New hits: k05, k08, k09, k18 and k24. Wrong hits stayed at 0 of 6, and no baseline hit was lost. With the encoder off, results are unchanged (keyword and spelling only).
  - `MeaningSearch.query_vector` embeds the query before `with_read_access` opens.
    - Its timeout is the smaller of 1.5 s and the turn's remaining time minus a 3 s reserve.
    - It is skipped under 0.25 s, for a blank query, with the encoder off, or on `Unavailable`. In each case search falls back to keyword.
    - Encoder time counts against the turn because it runs inside the tool call.
  - **Decision, passing the turn time:** the remaining time reaches the tool explicitly. Tools registered with `timed: true` (only `search_shop_knowledge` so far) receive `time_budget:`. The orchestrator passes `trace.remaining_seconds` when each call starts, prefetched reads included. Other handlers are called exactly as before.
  - `MeaningSearch.candidates` joins `plugent.search_embeddings` to the tool's own `applicable_scope`, so eligibility, item and category scope, and the variant scope all still apply.
    - The join is on account, kind, record id, the live row's revision and the model version, under the `assistant_read` policy.
    - It returns the 10 nearest above the floor.
    - `MeaningSearch.current` then drops any candidate whose stored digest no longer matches the live row's public text.
    - Matches are returned and referenced like keyword matches (`faq` source with the current revision).
  - **Decision, merging:** `RankFusion.merge` uses reciprocal rank (k=60) over two lists: the existing keyword-then-spelling order, and the meaning order. A row found both ways rises. At equal rank the keyword row comes first, so with no meaning matches the order is exactly the keyword order. At k=5 on T0.2, this and "keyword first, then meaning" give the same results.
  - **Decision, minimum similarity:** a fixed floor of **0.83** for knowledge.
    - Calibrated through the real tool path on T0.2. A scratchpad probe dumped every similarity, and floors and merge rules were simulated before the spec run.
    - The highest no-answer knowledge score is 0.816 (kn4, "who is your supplier", scoring the showroom entry). Floors at or below 0.81 return it, and 0.82 clears it by only 0.004. 0.83 gives up one hit (17 instead of 18) for 0.014 of headroom, because knowledge results become policy references.
    - The B2 rule (0.78 floor plus a margin over the shop mean) was rejected. It falls from 19 hits to 13 between margins 0.04 and 0.05, too sensitive for six no-answer cases.
    - Bangla-script questions score lowest (most correct answers at 0.80–0.83), so Bangla gains least: knowledge `bn` recall is 0.167.
    - The floor needs rechecking on more shops and real questions. That needs approval (A7 or later).
  - **Evaluation modes:** `search_evaluation_spec.rb` indexes shop A (as the restricted role, through the indexer policy) and applies `meaning_baseline` only when `PLUGENT_TEXT_ENCODER_URL` is set. Otherwise it applies the keyword `baseline` as before. `meaning_baseline` records the model version, and the spec fails if it differs from `TextEncoder::VERSION`. WebMock allows only the configured encoder host.
  - Specs:
    - `meaning_search_spec.rb` (2): timeout capped by the turn, then fallback when off, down, blank or nearly out of time.
    - `rank_fusion_spec.rb` (2).
    - `tool_registry_spec.rb` (+1): only timed tools receive the budget.
    - `orchestrator_spec.rb` (+1): the timed tool receives 45.0 s after a 15 s round of a 60 s turn.
    - `search_shop_knowledge_meaning_spec.rb` (4), as the restricted role with a fake concept encoder: a meaning-only match with its current reference; item scope still applies; private entries and other shops are excluded; nothing below the floor; nothing with the encoder off; keyword kept when the encoder fails; a changed revision or digest is ignored.
    - Mutation checks: removing the digest check fails the changed-record example, and removing the floor fails all 4.
  - Run:
    - Encoder off: `spec/db`, `spec/services/plugent`, `spec/jobs/plugent`, `spec/requests/api/v1/accounts/plugent` and `spec/configs`: 581 examples, 0 failures, 1 pending. Option B scorecard: 29 runs, 487 assertions, 0 failures.
    - Encoder on (local container on the stack's internal network): evaluation plus the meaning spec, 7 examples, 0 failures.
    - New files RuboCop clean. Changed files have no new offenses against HEAD.
  - Noted: onnxruntime 1.32 logs "Failed to persist telemetry device ID" at start-up. The encoder runs read-only on an internal network with no route out, so nothing can leave. Check the telemetry setting before running it anywhere with outbound access.
- [x] **B6 Catalogue meaning match.** Do the same for `search_catalogue`. Results remain candidates, and claims still need `get_product_details`.
  - **Result.** With the local encoder, catalogue recall rose from 0.641 to 0.734 (20 to 23 of 32 answerable). New hits: c10 "শীতের জ্যাকেট", c16 "sari" and c31 "alterations". Wrong hits stayed at the earlier n03 only, and no baseline hit was lost. Knowledge stayed at 0.607. `meaning_baseline` now records both.
  - `search_catalogue` is registered `timed: true` and embeds the query like B5. A blank query (browse) never embeds.
  - `CatalogueSearchQuery#fetch(query, vector:)` takes meaning candidates from the same `base_scope` as keyword search: visible items, `kind`, `category` and every `CatalogueEligibility` filter (price, stock, variant options). It loads the candidates' variants to rebuild their public text and drops any whose digest changed.
  - **Decision, SKU first:** an exact SKU match stays first. Fusion merges only the other keyword results with the meaning results. Without this, items found both ways outrank the SKU item, and the mutation check confirms that.
  - **Decision, floor:** **0.83**. On T0.2, floors 0.82–0.84 give the same 23 hits. The closest no-answer score is n01 at 0.819 (a gift-wrap question scoring the gift-wrap service). 0.83 clears it by 0.011 and keeps the lowest new hits (c10 at 0.846, c31 at 0.848) 0.016 above the floor. Items stay candidates, and claims still need `get_product_details`. The floor needs the same recheck on more shops as B5.
  - Specs:
    - `search_catalogue_meaning_spec.rb` (3), as the restricted role with the fake concept encoder: meaning-only candidates with current references; the hidden item and the other shop excluded; `max_price_bdt` and `kind` still apply; nothing with the encoder off; exact SKU pinned first; a live `custom_fields` withdrawal without a revision bump ignored by the digest check.
    - Shared helpers moved to `spec/support/plugent_meaning_search.rb` (restricted role and concept encoder), now used by the B4 and B5 specs too.
  - Run:
    - Encoder off: `spec/db`, `spec/services/plugent`, `spec/jobs/plugent`, `spec/requests/api/v1/accounts/plugent` and `spec/configs`: 584 examples, 0 failures, 1 pending. Scorecard: 29 runs, 487 assertions, 0 failures.
    - Encoder on: the evaluation, meaning and index specs pass. Other specs fail in this mode only because WebMock refuses the encoder host, and `WebMock::NetConnectNotAllowedError` is an `Exception` the client does not rescue. So meaning mode is run only on the evaluation and meaning specs.
    - New files RuboCop clean. Changed files have no new offenses against HEAD.
- [x] **B7 Owner view.**
  - Record how each search matched (exact, keyword, spelling or meaning) as counts in the trace, without text. Show this in the Test Chat trace.
  - Show the number of entries waiting for indexing in "What can Plugent answer?" via the `PublishedShopData` owner summary.
  - Do both in English and Bangla (`plugentTestChat.json`, `plugentAnswerPreview.json`, `bn.json`). Check at 375px.
  - Specs: `TestChat.spec.js`, `AnswerPreview.spec.js`, `answer_preview_spec.rb`.
  - **Result, trace:**
    - `search_catalogue` and `search_shop_knowledge` return `internal_meta: { matches: { exact:, keyword:, spelling:, meaning: } }` for the rows they return. Each row counts once, by its strongest way: exact SKU, then keyword, then spelling, then meaning only. A browse with no query has no counts.
    - `Orchestrator#execute_validated` reads the counts before the provider projection, which already strips `internal_meta`, so the model never sees them.
    - `TurnTrace#record_tool_result(matches:)` stores integers 0–1000 only. `PreviewDiagnostics` lets them through on `tool_call` events as numbers.
    - Test Chat shows a "Found by: 1 exact SKU · 2 keyword · 1 meaning" line (Bangla "যেভাবে পাওয়া গেছে: …") under each search, and "no results" when a search returned nothing.
  - **Result, owner summary:**
    - `PublishedShopData#owner_summary` adds `meaning_search`: `{ enabled: false }` when the encoder is off, otherwise `{ enabled: true, waiting_count: n }`.
    - `n` counts searchable published records (the same scopes the indexer and search use) with no vector for their current revision and model. It is read in the owner's own context through the B3 `owner_access` policy.
    - It is not part of the review digest (published, draft and details only), so a count that changes during indexing cannot make a review stale.
    - "What can Plugent answer?" shows one status line under "Needs attention": off, waiting (with the count, and that keyword search already finds those records), or up to date. It does not affect the "no gaps" message.
  - **Decision, digest-only withdrawals:** the waiting count compares revision and model, not the content digest, so it stays one SQL count per kind. A trigger withdrawal that changes text without a new revision is handled by search (the digest check drops the vector) and by the next index run, but does not appear in the count.
  - English and Bangla strings: `plugentTestChat.json` (traceMatches, matchExact/Keyword/Spelling/Meaning/None), `plugentAnswerPreview.json` (meaningSearchOff/Waiting/Ready) and `bn.json`. The diffs only add keys.
  - **375px check:**
    - Both components were mounted in vitest with fixture data, in English and Bangla, through a temporary harness spec that was deleted afterwards and not committed. The rendered HTML was combined with Tailwind CSS compiled from the dashboard config and `_next-colors.scss`, then screenshotted by local headless Chrome at 375px with a throwaway profile and background networking off.
    - The Test Chat trace (token lines from A5, and the match lines) and the "Needs attention" status wrap inside their cards, with no horizontal overflow in either language. Bangla renders with Noto Sans Bengali.
    - This is a component render with fixture data, not a signed-in check on the full local stack. The full-stack check needs Platform Admin and Owner accounts set up by you (README).
  - Specs:
    - `preview_diagnostics_spec.rb` (+1): counts kept on tool calls only, as numbers; markers dropped.
    - `orchestrator_spec.rb`: counts reach the trace, invalid values are dropped, and the tool message sent to the provider is exactly the payload without `internal_meta`.
    - Both meaning specs assert the counts: knowledge 1 meaning; catalogue 1 exact, 2 keyword, 1 meaning; none for a browse.
    - `answer_preview_spec.rb` (+1), as the restricted runtime role: off; 2 waiting after publishing; 0 after indexing; the other shop's own count (1) is unaffected.
    - `TestChat.spec.js`: match lines in English and Bangla, and none for non-search tools.
    - `AnswerPreview.spec.js` (+4): off, waiting and up to date in both languages, and no line when the summary has none.
  - Run:
    - Rails `spec/db`, `spec/services/plugent`, `spec/jobs/plugent`, `spec/requests/api/v1/accounts/plugent` and `spec/configs`: 586 examples, 0 failures, 1 pending. Scorecard: 29 runs, 487 assertions, 0 failures.
    - Vitest Plugent folder: 7 files, 64 tests passed.
    - ESLint and RuboCop: no new findings on changed files against HEAD, and new files are clean.

## Follow-ups after C2

- **Preflight inventory** (`bafaa6f`). `tools/preflight/preflight.py` now expects the five `live_*` snapshots, `publication_versions`, `publication_requests` and `search_embeddings`. The runtime may only read snapshots and versions, may only insert publication requests (three columns), and keeps full access to seller, spend and index tables, with DELETE on `search_embeddings`. Snapshots and requests need RLS without FORCE, because the owner-run publisher writes them. All other tables need forced RLS. The query moved into `database_sql()`. It was run on a fresh schema for a restricted role with the local runtime grants and passed. Six deliberate breakages each failed it: insert on a snapshot, update on versions, delete on requests, no delete on the index, unforced RLS on a seller table, and RLS disabled on a snapshot. `test_preflight.py`: 16 tests OK.
- **Platform Admin on phones** (`2a3d378`). The LLM controls layout had no viewport tag, so a phone rendered it at 980px, and a narrow window overflowed to 464px. It now has the tag, and both tables scroll inside their own containers. With 375px phone emulation over the Chrome DevTools protocol, the page lays out at 375px with no overflow in English, Bangla and the empty state. `plugent_llm_controls_spec.rb`: 4 examples, 0 failures.
  - Measurement note: headless Chrome reports `innerWidth` 500 to scripts in a 375px window, but lays out CSS at 375px when it takes the screenshot. So the earlier 375px screenshots are valid, and widths were measured through DevTools emulation instead.
- **Launcher text encoder** (`cb9e2c7`). An optional `textModelVolume` in the private `local.json` adds `PlugentBrain/docker/plugent-text/compose.local.yaml`. On `start` it also builds `plugent-text-encoder:local`, and the encoder is part of the health check and `resume`. Tests never use it.
  - Checked with throwaway settings under a scratch HOME: no setting keeps the old services; a volume adds `text-encoder`; a malformed name and a missing volume fail with clear messages.
  - In a scratch Compose project with the same two files, Rails reached the encoder at `http://text-encoder:8091`, got a 384-value unit vector, and had no outbound DNS. Everything scratch was removed.
  - `README.md` explains how to download the pinned files, fill the volume, and turn the encoder on and off.

## Finish

- [x] **C1 Regression.** Run `node scripts/local.cjs test`, the Option B scorecard and `python3 tools/preflight/test_preflight.py`. Record the real pass, fail and pending counts.
  - `node scripts/local.cjs test` at `10f8b4c` (fresh test image, disposable project, volumes removed afterwards, exit 0, Rails part 2 min 22 s):
    - Rails: 729 examples, 0 failures, 6 pending. The pending are five MFA examples skipped because MFA is not configured, and the opt-in live Groq smoke test.
    - Vitest: 9 files, 99 tests passed.
    - Option B scorecard: 29 runs, 487 assertions, 0 failures, 0 errors.
  - The text encoder is not part of this run, so it covers keyword and spelling search. Meaning mode was covered by the evaluation, meaning and index specs in B5–B7.
  - `python3 -I tools/preflight/test_preflight.py`: 14 tests OK. The preflight's own table list is out of date (see known issues).
- [x] **C2 Documentation.** Update `README.md`, `AGENTS.md`, `docs/SYSTEM.md` and `docs/ROADMAP.md` together. Mark this file with its final status, revision and continuing purpose.
  - `README.md`: search behaviour and the off-by-default encoder in the Test Chat section; the optional `cachedInputUsdPerMillion` and the Platform Admin cache figure in the live-mode section.
  - `AGENTS.md`: one rule for search order, embeddings, the stable prompt prefix, no cross-turn caching and full-price reservation.
  - `docs/SYSTEM.md`: a Search row in the code map and a "Search and prompt caching" section.
  - `docs/ROADMAP.md`: results and open work for this branch at the top.
  - `docs/DEVELOPER-SETUP.md`: the optional cached rate beside the `live.json` example.
  - This file: final status, revision and continuing purpose at the top.

**Order** · T0.1, T0.2, A1–A5, B1, B2–B5, B6–B7, A6, A7 when approved, then C1 and C2. Use one branch per task from the latest `dev-next`. Keep database and interface changes in separate PRs.

## Known issues outside this plan

Fixed after C2 (see follow-ups): `tools/preflight/preflight.py` listed the `plugent` tables from before B09 and expected insert and update on every table, so a receipt from today's schema would have failed.

`get_delivery_fee.rb:123` matches area names anywhere in the location text. "Mohammadpur, Magura" would likely get the inside-Dhaka fee, although `docs/SYSTEM.md` describes exact matching. This was found by reading the code, not by running it.

## Master prompt

```
You are working on Plugent (app in PlugentBrain/). It is an AI shopping assistant for
small shops, tested in Owner Test Chat. The AI is a tool-calling agent: it calls read-only
tools, cites reference IDs, and Rails inserts the verified facts.

Project: add hybrid search (keyword + pg_trgm + pgvector) inside the existing search tools,
and make prompts cache-friendly. Plan, background and task status:
docs/SEARCH-AND-CACHING-PLAN.md. Your task: <TASK ID>. Do only this task.

Before coding:
1. Fetch, branch from the latest origin/dev-next, record the SHA.
2. Read AGENTS.md, docs/SYSTEM.md, docs/ROADMAP.md, the whole plan doc, and upgrade-plan
   steps B11–B12 (search) or B16–B17 (provider and usage) in
   docs/true-agentic-upgrade-plan-by-orion.md.
3. Read the code and specs for your task before changing them. Line numbers in the plan
   may have drifted.

Rules that must not break:
- Offline, fictional data only. No live provider calls, spend or customer messages without
  separate written approval. Never print keys.
- Keep tenant isolation (RLS, AssistantContext), B09 publication and stale-turn checks, the
  accepted-turn boundary, and exact quote arithmetic in calculate_quote.
- Every seller claim needs a current ref. Search results are candidates, never facts.
- Embeddings: public fields only, keyed by record id + revision, in a table outside the
  publication-version trigger. Keyword search must still work when the encoder is off.
- Caching: never cache answers or tool results across turns. Keep the spend reservation at
  full price.
- Database changes go in their own PR with a versioned helper under db/plugent. Coordinate
  migration timestamps with the schema owner. Test fresh load, upgrade, denied cross-shop reads.
- User-facing changes need a visible Owner or Platform Admin view in English and Bangla,
  checked on a narrow screen.

Finish:
- Run focused specs, then the regression your task touches. Report pass/fail counts and real
  failures. Don't call it done without results.
- Mark this task [x] in the plan doc and add its results and any decisions under it.
- Summarize what changed, what was tested and what is left. Ask before pushing or opening a PR.
```
