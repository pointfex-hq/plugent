# Plugent — Phase 2.1 Foundation WBS & Target Architecture

**Prepared from:** `FORENSIC_CODEBASE_AUDIT_REPORT.md`  
**Audited baseline:** `c0e0ab8` (`dev` / `feature/next-improvement`)  
**Purpose:** Phase 2.1 is the foundation owner package. The owner completes it before the other three team packages begin implementation.

---

## 1. Product outcome

Build a working, genuinely agentic AI assistant prototype for online sellers.

A customer should be able to ask natural, multi-turn questions. The LLM should decide whether it needs business data, choose an allowed tool, provide structured arguments, receive real results from Plugent, and then answer using those results. It must be able to call another tool when the first result reveals that more information is needed.

The first working surface is the existing **owner-only Test Chat**. Meta channels are deliberately not part of Phase 2.1. The same conversation engine should be reusable by a future channel adapter.

The prototype must work with the user's current Groq free-tier access. Paid providers and a local OpenAI-compatible endpoint should be possible to configure later without rewriting the agent engine.

## 2. What the audit establishes

The audit reports that Plugent currently has:

- A Rails 8 / Ruby 3.4 modular monolith forked from Chatwoot CE.
- PostgreSQL 16, a dedicated `plugent` schema, forced RLS policies, Redis, and Sidekiq.
- Catalogue, variants, images, business settings, knowledge entries, CSV import, owner setup, and an owner-only Test Chat.
- Existing Gemini and Groq HTTP adapters and a local CLIP image-matching service.
- A deterministic regex/router/template response engine.

The audit also confirms that the current system is **not yet agentic**:

- No LLM tool definitions, structured tool arguments, tool dispatcher, or tool-execution loop.
- At most one constrained LLM call per turn, disabled by default.
- No conversation transcript history sent to the LLM.
- Shop instructions, tone, language, product descriptions, and most custom attributes are not used by the text assistant.
- Text search is restrictive lexical matching; no text RAG or semantic retrieval.
- Live Meta channels do not call Plugent AI services.
- Fresh migrations fail, schema dumping omits schema helpers, one restricted runtime grant is missing, and default Compose roles bypass forced RLS.
- Plugent controllers, models, jobs, and RLS lack direct automated coverage.

These findings are the starting evidence, not a reason to preserve the current design.

## 3. Recommended target architecture — keep it small

```text
Owner Test Chat (Phase 2.1)
        |
        v
Authenticated Shop Context
        |
        v
Shared Conversation Engine
  - load shop instructions / tone / language
  - load recent conversation context
  - build model messages and allowed tool schemas
        |
        v
Provider Interface
  - Groq (initial prototype)
  - Gemini (existing adapter, if retained and brought to same contract)
  - optional OpenAI-compatible endpoint (e.g. local Ollama)
        |
        v
Agent Orchestrator
  1. Send messages + tool definitions to the selected model
  2. Validate returned tool calls
  3. Execute only allowlisted Rails tools
  4. Return tool results to the model
  5. Repeat within strict limits, or produce final answer
        |
        v
Allowlisted Read-only Business Tools
  - search catalogue
  - get product details / variants / price / stock
  - search active shop knowledge
  - calculate configured delivery fee
        |
        v
Tenant-scoped Rails services + PostgreSQL
```

### Important boundaries

1. **The LLM never connects directly to PostgreSQL.** It only sees a small allowlist of tool schemas.
2. **The LLM never chooses the shop/account.** The trusted authenticated request or future channel identity resolves the account. The server injects that account context into every tool.
3. **Tool arguments are untrusted.** Validate JSON shape, types, lengths, allowed values, record ownership, and result limits before execution.
4. **No arbitrary SQL, Ruby evaluation, shell execution, unrestricted HTTP, or generic database tool.**
5. **Start read-only.** No order creation, stock decrement, discounts, refunds, payment links, courier booking, or other irreversible actions in this foundation.
6. **Use the existing Sidekiq-backed Test Chat request lifecycle where it remains sound**, but replace the text reply decision path with the new agent runtime. Do not bolt tool calling onto the old 923-line `GroundedReply` as another layer of special cases.
7. Keep existing safety checks only where they are still correct and useful. Rework or remove brittle regex behavior when it blocks natural language. Do not keep two competing text engines after the new path is verified.
8. Photo matching can remain a separate capability for now. It must not block the text agentic prototype.

## 4. LLM provider strategy: free first, switchable later

### Initial prototype

Use the existing Groq account and a model that supports tool calling. The audit already identifies `openai/gpt-oss-20b` as the configured Groq model. Groq's current documentation explicitly describes local function calling as: send tool schemas, receive structured tool calls, execute them in the application, send tool results back, and continue until the model returns a final response or the application reaches its limit. The model documentation lists GPT-OSS 20B as supporting local tool use.

### Provider switching requirement

Create one normalized provider contract for the agent runtime. Provider-specific adapters translate that contract to the provider's API format.

Configuration should be server-side and allow changing, without application-code edits:

- provider name
- model ID
- API base URL where applicable
- API key / secret reference
- request timeout and output limit
- whether the provider supports tool calling / required capabilities

Keep the current Gemini and Groq adapters if they can be safely brought to the same contract. A generic OpenAI-compatible adapter may be used for compatible endpoints such as local Ollama if it avoids unnecessary duplication. Do not add a large AI framework just to achieve provider switching.

Do not expose API keys or provider credentials to Vue or the browser. Do not let shop owners submit arbitrary provider URLs or secrets.

### Free-tier reality

Groq is suitable for a low-volume prototype and tool-calling experiments. Its free-tier quotas can limit request rate and daily use; the exact limits are account/model-specific and can change. Handle `429`, `503`, timeouts, invalid tool calls, and provider outages gracefully. Do not promise production concurrency based on a free tier.

A local Ollama endpoint may be supported as an optional provider. The user's current machine has 16 GB RAM and no GPU, so local inference should be treated as an optional CPU prototype with model-size/latency trade-offs—not as the default performance target.

## 5. Database and retrieval decisions

### Keep PostgreSQL as the source of truth

The current catalogue already has relational fields for product identity, price, stock, status, variants, and account ownership. Keep those authoritative fields relational.

Keep `JSONB` for genuinely variable shop-specific attributes such as material, warranty, RAM, allergens, shade, and other custom product properties. Do not move core price, stock, SKU, status, or variant identity into arbitrary JSON.

The existing `knowledge_entries` table remains the source for published shop policies and FAQs, subject to correcting its current classification/retrieval defects.

### Do not add a separate vector database now

The audit says PostgreSQL already has `pgvector` and `pg_trgm` extensions. `pgvector` is currently used for 512-dimensional image embeddings only. There is no text embedding pipeline.

For the first text-agent prototype:

1. Fix catalogue and knowledge retrieval so it actually reads descriptions and custom fields.
2. Use PostgreSQL filtering plus suitable full-text / trigram indexes and ranking for ordinary product and FAQ lookup.
3. Return concise, structured, tenant-scoped tool results to the LLM.
4. Build a fresh evaluation set containing paraphrases, Bangla, Banglish, English, ambiguous follow-ups, and unseen product attributes.
5. Add text embeddings to existing PostgreSQL/pgvector only if evaluation demonstrates that lexical/hybrid search is insufficient.

A separate Pinecone, Qdrant, Weaviate, or other vector service is not justified by the current audit evidence. Revisit only if scale or retrieval evaluations justify it.

### Owner-provided files

The current implementation supports catalogue CSV and text knowledge intake; it does not establish a verified general PDF/spreadsheet/document ingestion pipeline. Do not pretend those formats already work. Plan the supported ingestion formats as a later package after the core tool and knowledge contracts are stable.

## 6. Security and tenant isolation requirements

The audit identifies a critical mismatch: current RLS and `ShopContext` require an authenticated administrator actor. Future customer webhooks will not have such a human user. Never solve this by impersonating an administrator.

Phase 2.1 must establish a safe runtime boundary:

- Owner Test Chat continues to require the authenticated owner and account membership.
- Agent tool execution receives a trusted, server-created shop context.
- Future non-human assistant execution must use a dedicated least-privilege runtime identity/context, not an owner identity.
- The database role used by the application must not be a PostgreSQL superuser and must not have `BYPASSRLS`.
- RLS must fail closed when tenant context is missing.
- Read tools must be restricted to the selected account and only active/published customer-visible data.
- Cross-account tool arguments or IDs must never return another shop's data.
- Add real database/RLS tests; mocks alone are not sufficient.
- Do not open live Meta webhooks in this phase.

Codex must inspect the existing RLS implementation and propose the smallest safe change before editing policies. The audit's proposed service-role direction is a requirement to solve, not a pre-approved SQL implementation.

## 7. Phase dependency map

The four packages are sequential integration milestones. Exact scopes for the other members will be issued after Phase 2.1 is implemented and reviewed.

| Package | Owner | High-level responsibility | Dependency |
|---|---|---|---|
| **2.1** | You | Reliable DB/security foundation, provider contract, real tool-calling loop, initial read-only tools, working Test Chat prototype | Audit baseline |
| **2.2** | Member A | Expand business-data coverage: stronger catalogue/knowledge retrieval and supported owner-data intake formats | Requires merged 2.1 tool/provider contracts |
| **2.3** | Member B | Advanced customer conversation behavior: recommendations/comparisons, ambiguity handling, richer multilingual behavior, and agreed handoff improvements. It extends—not rebuilds—the basic memory/persona delivered in 2.1. | Requires 2.1 agent engine and 2.2 stable tool/data outputs |
| **2.4** | Member C | Integrated evaluation, reliability/security hardening, safe operational visibility, and remaining agreed prototype gaps | Requires 2.1–2.3 merged and testable |

This is a dependency outline, not permission to build speculative features now. After your 2.1 PRs are merged, the other packages will be refined against the actual merged code. If the audit or implementation proves a different split is safer, revise it before creating their issues.

---

# 8. Phase 2.1 — Owner WBS / GitHub issues

Create one GitHub issue for each item. Use the IDs below as labels in the title/body. The issue count is eight because these are separable reviewable deliverables; do not split them further unless implementation evidence requires it.

## P2.1-01 — Repair database boot, migrations, schema dump, and runtime grants

**Goal:** Make the existing database foundation reproducible before building the agent.

**Audit evidence:**
- `PlugentBrain/db/plugent/setup_schema_v1.rb`
- `PlugentBrain/db/migrate/20261209094730_add_plugent_delivery_zone_fees.rb`
- `PlugentBrain/config/initializers/monkey_patches/schema_dumper.rb`
- `PlugentBrain/db/schema.rb`
- `plan/gate-1/phase1-runtime.sql`
- `PlugentBrain/app/jobs/plugent/index_catalogue_photo_job.rb`

**Scope:**
- Resolve the duplicate delivery-fee columns that make a fresh `db:migrate` fail.
- Correct the schema dumper so all required Plugent schema helpers survive a fresh schema dump/load.
- Correct the restricted runtime grant needed by photo embedding updates.
- Preserve existing data and migration history; do not casually rewrite or squash applied migrations.
- Add regression coverage for fresh migration and schema load/dump behavior.

**Acceptance criteria:**
- A fresh database can migrate successfully.
- A schema dump followed by schema load preserves all Plugent tables, columns, policies, and required helpers.
- The restricted runtime can perform only the intended photo embedding update.
- Existing tests still pass; regression tests fail on the old defects and pass after the fix.
- No destructive data migration or superuser workaround is introduced.

**Dependencies:** None. Complete first.

## P2.1-02 — Establish a secure tenant-scoped assistant runtime context

**Goal:** Separate authenticated owner access from the future non-human assistant execution identity without weakening RLS.

**Audit evidence:**
- `PlugentBrain/app/services/plugent/shop_context.rb`
- `PlugentBrain/db/plugent/owner_tables_v1.rb`
- all `PlugentBrain/db/plugent/*.rb` schema helpers and RLS policies
- `plan/gate-1/restricted-runtime.sql`
- `plan/gate-1/phase1-runtime.sql`
- `PlugentBrain/docker-compose*.yaml`

**Scope:**
- Keep owner Test Chat authorization tied to the authenticated account administrator.
- Design and implement a least-privilege assistant runtime context for server-authorized tool reads. Do not impersonate an admin.
- Ensure account identity is supplied by trusted server context, never by model-generated tool arguments.
- Ensure all reads are account-scoped and customer-visible/published-only where appropriate.
- Fix local/test runtime role configuration so it does not use PostgreSQL superuser or `BYPASSRLS`.
- Fail closed if tenant context is missing or invalid.
- Keep live channel wiring out of scope.

**Acceptance criteria:**
- Owner A cannot access Owner B's catalogue or knowledge through any assistant tool.
- Missing tenant context denies access.
- The assistant runtime cannot write owner-only business data.
- Database tests exercise real RLS under the restricted runtime role.
- No policy grants broad cross-tenant access or relies only on application filters.

**Dependencies:** P2.1-01.

## P2.1-03 — Normalize and configure the LLM provider contract

**Goal:** Make provider/model selection replaceable without rewriting the agent.

**Audit evidence:**
- `PlugentBrain/app/services/plugent/assistant/provider_adapter.rb`
- `provider_router.rb`
- `provider_circuit.rb`
- `gemini.rb`
- `groq.rb`
- `provider_prompts.rb`
- `plan/evidence/phase2-answer-quality/provider-layer.md`

**Scope:**
- Define one provider-neutral request/response contract that can carry conversation messages, tool definitions, tool-call requests, tool results, final text, usage, and provider errors.
- Bring the Groq adapter to the contract first and retain Gemini only if it can support the same required behavior.
- Make provider, model ID, endpoint where applicable, and secrets configurable server-side rather than limiting the implementation to hardcoded model IDs.
- Support the Groq tool-calling format and leave a clean path for an OpenAI-compatible local endpoint such as Ollama.
- Keep timeouts, bounded output, safe error handling, rate-limit handling, and secret redaction.
- Do not add LangChain, LangGraph, or another orchestration framework.

**Acceptance criteria:**
- Groq can return structured tool calls through the provider contract.
- Switching configured provider/model does not require changing agent orchestration or business tools.
- Unsupported provider capabilities fail clearly rather than silently pretending to support tools.
- API keys never appear in frontend code, logs, traces, or error responses.
- Adapter tests cover successful tool calls, malformed calls, 429/503, timeout, invalid output, and provider switching.

**Dependencies:** P2.1-01. May be developed in parallel with P2.1-02 if file ownership permits.

## P2.1-04 — Build the bounded agent orchestration loop

**Goal:** Replace the current single-shot LLM helper with a real LLM → tool → result → LLM loop.

**Audit evidence:**
- `PlugentBrain/app/services/plugent/assistant/grounded_reply.rb`
- `router.rb`
- `interpreter.rb`
- `model_contract.rb`
- `tailored_reply.rb`
- `preview_turn_job.rb`

**Scope:**
- Create a clean agent runtime/orchestrator using the normalized provider contract.
- Supply system instructions, business context, recent messages, current customer message, and only the tools allowed for this turn.
- Let the LLM choose whether to call tools and which allowed tool to call.
- Validate every tool name and argument payload before dispatch.
- Feed actual tool results back to the model and allow another bounded decision.
- Set strict configurable limits for model rounds, tool calls, message size, output size, per-call timeout, and total turn time.
- Prevent loops, repeated identical calls, unknown tools, malformed arguments, and oversized results.
- Produce a grounded final response or a safe fallback when the provider/tool fails.
- Keep deterministic emergency/human-handoff policy checks where justified, but do not let regex intent routing remain the primary decision-maker.
- Do not expose hidden chain-of-thought. Any debug trace must show observable events (tool name, validated arguments, result summary, timing, provider/model, errors), not private reasoning.

**Acceptance criteria:**
- At least one user request causes a real tool call, a tool result is returned to the model, and the model produces a final answer based on that result.
- A request can use more than one tool step when needed, within configured limits.
- Unknown or malformed tool calls are rejected safely.
- A provider outage or exhausted budget produces a safe, understandable fallback.
- Tests verify the loop, limits, tool result round-trip, and failure paths.

**Dependencies:** P2.1-02 and P2.1-03.

## P2.1-05 — Implement the first tenant-safe read-only business tools

**Goal:** Give the agent a small but useful set of real capabilities.

**Audit evidence:**
- `PlugentBrain/app/services/plugent/assistant/retrieval.rb`
- `PlugentBrain/app/models/plugent/catalogue_item.rb`
- `catalogue_variant.rb`
- `knowledge_entry.rb`
- `business_setting.rb`
- `PlugentBrain/app/controllers/api/v1/accounts/plugent/catalogue_controller.rb`
- `PlugentBrain/app/controllers/api/v1/accounts/plugent/knowledge_controller.rb`

**Initial tool set:**
1. `search_catalogue` — search products/services by name, SKU, alias, category, and relevant attributes.
2. `get_product_details` — return description, custom attributes, variants, current price/price mode, and stock state.
3. `search_shop_knowledge` — search active, public shop policies/FAQs.
4. `get_delivery_fee` — return the configured flat/inside/outside fee and ask for a location only when the saved configuration genuinely requires it.

**Scope:**
- Reuse and repair existing Rails domain services where appropriate; do not let the LLM query ActiveRecord directly.
- Return small structured results with source record IDs and clear unknown/null values.
- Respect product status, active knowledge publication, and account scope.
- Fix current false refusals caused by ignored descriptions/custom fields and overly restrictive FAQ filtering.
- Do not invent missing stock, price, material, policy, or delivery values.
- Do not implement order, discount mutation, payment, courier, refund, or inventory-write tools.

**Acceptance criteria:**
- The agent can find a product using a natural paraphrase and retrieve its actual description/custom fields and variants.
- It can answer price/stock only from current stored values and explicitly distinguish unknown stock from zero stock.
- It can retrieve a relevant active policy without dropping valid addresses, phone numbers, URLs, or currency values merely because those appear in the policy.
- Tools cannot return archived/hidden/private data unless an explicit owner-only use case requires it.
- Tests cover multiple matches, no matches, ambiguous results, null fields, cross-account IDs, and Bangla/Banglish/English queries.

**Dependencies:** P2.1-02 and the tool contract from P2.1-04.

## P2.1-06 — Add conversation context and shop persona to the agent request

**Goal:** Make the agent remember the current Test Chat conversation and communicate according to the shop's saved configuration.

**Audit evidence:**
- `PlugentBrain/app/services/plugent/assistant/conversation_state.rb`
- `preview_turns.rb`
- `preview_turn_job.rb`
- `PlugentBrain/app/models/plugent/business_setting.rb`
- `setup_profile.rb`
- `catalogue_item.rb`

**Scope:**
- Define a small conversation-memory interface so Test Chat history can later be supplied by a channel adapter.
- For the prototype, persist a bounded recent message window for each signed preview session using the existing suitable storage (Redis is acceptable); use TTL, strict account/session scoping, and size limits.
- Preserve enough recent user/assistant turns for natural follow-ups and corrections.
- Include saved shop name, tone, language, and owner instructions in the system context with clear separation between trusted instructions and untrusted customer/shop data.
- Make relevant product descriptions and custom attributes available through tools rather than dumping the whole catalogue into the prompt.
- Do not build long-term customer profiling or a complex memory database in this phase.

**Acceptance criteria:**
- A multi-turn sequence such as “show me a panjabi” → “black” → “L” → “price?” → “material?” retains the correct context when the required data exists.
- Product switching and explicit corrections update the current context instead of leaving stale product selections.
- The assistant follows configured shop tone/language where possible.
- Conversation history is bounded, expires as intended, and cannot leak across shops or preview sessions.
- Tests cover follow-ups, corrections, language changes, session expiry, and cross-tenant isolation.

**Dependencies:** P2.1-04 and P2.1-05.

## P2.1-07 — Connect the new agent runtime to Owner Test Chat

**Goal:** Make the actual product demo use the new shared engine.

**Audit evidence:**
- `PlugentBrain/app/controllers/api/v1/accounts/plugent/test_chat_controller.rb`
- `PlugentBrain/app/jobs/plugent/preview_turn_job.rb`
- `PlugentBrain/app/services/plugent/assistant/preview_policy.rb`
- `PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/TestChat.vue`
- `workspaceApi.js`

**Scope:**
- Route text Test Chat turns through the new agent runtime.
- Keep the current authenticated owner-only boundary and async job/polling lifecycle if it remains reliable.
- Make the “Enable assistant” UI reflect and update the persisted backend setting; remove the misleading local-only toggle.
- Show clear provider/tool errors and safe fallbacks without exposing secrets or internal stack traces.
- Provide a minimal owner-only execution trace for debugging observable tool events. Do not display private chain-of-thought.
- Keep the future channel adapter boundary clean: Test Chat should be an input/output adapter, not a second AI engine.
- Do not wire Meta channels in this issue.

**Acceptance criteria:**
- Test Chat demonstrably uses the new agent loop, not the old regex/template path for ordinary text turns.
- The assistant toggle reads/writes the real backend setting.
- Owner can inspect which tools were called and whether they succeeded, without seeing private model reasoning or secrets.
- Photo matching still behaves as an independent existing capability if retained.
- Frontend and backend tests cover the main success and failure flows.

**Dependencies:** P2.1-04, P2.1-05, and P2.1-06.

## P2.1-08 — Add end-to-end agent tests, fresh evaluations, and update existing docs

**Goal:** Prove the foundation works and leave the repository documentation truthful.

**Audit evidence:**
- Existing Plugent specs under `PlugentBrain/spec/services/plugent/`
- Existing preview evaluation assets under `docs/` and `plan/evidence/phase2-answer-quality/`
- `docs/team/ARCHITECTURE_OVERVIEW.md`
- `docs/team/STATUS.md`
- `docs/team/OPEN_ISSUES.md`
- `docs/team/HOW_TO_RUN.md`
- `plan/Plugent Main SRS by Team Pointfex.md`

**Scope:**
- Add new, previously unused evaluation cases. Existing text holdouts are spent and must not be represented as fresh independent holdouts.
- Test realistic Bangla, Banglish, English, multi-turn product selection, variants, product switching, material/custom attributes, policies, delivery, ambiguous requests, missing data, and prompt-injection attempts.
- Add integration tests that exercise the real provider/tool contract with a deterministic fake provider, plus a small opt-in live Groq smoke test that is never required for normal CI.
- Add real database/RLS tests for tenant isolation.
- Record measured behavior and known free-tier limitations without claiming production-scale readiness.
- After implementation and verification, update relevant existing Markdown/SRS/runbook/status/architecture documents. Consolidate stale contradictions; do not create redundant documentation or rewrite unrelated upstream Chatwoot docs.

**Acceptance criteria:**
- The full relevant RSpec/Vitest suite passes.
- Fresh DB migration/schema-load checks pass.
- Agent integration tests prove tool selection, tool execution, tool-result reuse, bounded multi-step calls, and safe failures.
- Fresh evaluation results include unseen cases and clearly distinguish automated scoring from human Bangla review.
- Existing documentation accurately describes what is implemented, what remains deferred, provider setup, database/security behavior, and how to run Test Chat.
- PR includes test commands/results, changed-file summary, migration notes, and remaining limitations.

**Dependencies:** All P2.1 issues. This is the final integration/acceptance issue.

---

## 9. Suggested implementation / PR order

Use one branch and PR per issue if that fits your GitHub workflow. Merge into `dev` only after review.

1. `P2.1-01` — database baseline.
2. `P2.1-02` — tenant-scoped runtime and RLS.
3. `P2.1-03` — provider contract (can be developed alongside 02, but merge after 01).
4. `P2.1-04` — agent loop.
5. `P2.1-05` — read-only tools.
6. `P2.1-06` — memory and shop context.
7. `P2.1-07` — Test Chat integration.
8. `P2.1-08` — integrated tests, fresh evaluations, documentation.

Do not start dependent work before its contract is merged. If two issues are worked on simultaneously, keep file ownership separate and agree on the interface first.

## 10. Codex implementation prompt — use in the existing Plugent project

Use this prompt after creating the Phase 2.1 GitHub issues. Start a fresh Codex conversation inside the existing Plugent project. For each task, replace `<ISSUE_ID>` with the GitHub issue being implemented.

---

### Prompt

You are the senior engineer implementing one assigned Phase 2.1 issue in the existing Plugent repository.

**Assigned issue:** `<ISSUE_ID>`  
**Target branch:** a dedicated issue branch based on the latest `dev`  
**PR target:** `dev`

#### Product goal

Plugent must become a genuinely agentic, multi-tenant AI assistant for online sellers. The first working interface is the authenticated owner Test Chat. The LLM must be able to select allowlisted business tools, send structured arguments, receive actual backend results, make bounded follow-up tool calls, and produce grounded answers.

The initial prototype uses the user's Groq free-tier account. Provider/model selection must be replaceable through server-side configuration. A paid provider or optional local OpenAI-compatible endpoint must not require rewriting the agent engine.

#### Source of truth and engineering freedom

- Read the assigned GitHub issue and the current merged architecture/WBS document first.
- Inspect the actual current branch, code, tests, migrations, and repository instructions before editing.
- The forensic audit is evidence from baseline `c0e0ab8`, not a guarantee that every path remains unchanged. Verify the current code and line references.
- Existing code, SRS, Markdown files, previous plans, and old architectural choices are not binding if they are harmful, unnecessary, or inferior to the product goal.
- You may replace, simplify, or remove legacy code when the assigned issue requires it. Explain the reason and migration impact.
- Do not invent existing files, methods, schemas, environment variables, or capabilities. If a suggested path does not exist, inspect the repository and follow its actual conventions.
- Do not expand beyond the assigned issue. Do not start later members' work or implement Meta channels, orders, payments, courier booking, refunds, or write-capable business tools unless the issue explicitly authorizes it.
- Do not add LangChain, LangGraph, a separate vector database, a new microservice, or a large framework without a demonstrated requirement and explicit approval.
- PostgreSQL remains the source of truth for catalogue and shop policies. Keep core price/stock/SKU fields relational; use JSONB for genuinely variable custom attributes. Do not add text embeddings/vector infrastructure unless the issue's acceptance criteria and measured retrieval evidence justify it.
- Never expose provider secrets to the browser or logs.
- Never give the LLM direct database, shell, arbitrary HTTP, or arbitrary code execution access.
- The model cannot choose tenant/account identity. Tenant context must come from trusted server-side authorization and be enforced in database queries/RLS.
- Do not impersonate an administrator for assistant runtime access.
- Never claim tests passed unless you ran them and observed the result.

#### Working method

1. Read the issue, acceptance criteria, dependency status, current `dev` history, `AGENTS.md`, and relevant existing code.
2. State a short implementation plan and identify the exact files you expect to change. If the issue conflicts with the current code or architecture, stop and explain the evidence before making a risky change.
3. Write or update focused tests first where practical. Use red/green/refactor for behavior changes.
4. Implement the smallest complete solution that satisfies the issue.
5. Keep changes within the issue's ownership boundary. Avoid unrelated refactors and formatting churn.
6. Run the narrow tests, then the relevant broader tests. For DB/RLS work, test with the actual restricted role and real PostgreSQL policies—not only mocks.
7. Inspect the final diff for tenant leaks, unsafe tool dispatch, secret logging, unbounded loops, prompt-injection weaknesses, stale tests, and accidental unrelated changes.
8. Do not update broad project documentation in every issue. Documentation updates belong in P2.1-08 unless the assigned issue requires an essential contract/runbook update.
9. Do not merge to `dev` yourself. Prepare the issue branch and PR for owner review.

#### Agent loop requirements (only when implementing P2.1-04 or dependent work)

- Provider request contains conversation messages and only the allowed tool schemas.
- Tool name and arguments are validated against an allowlist and strict schema before execution.
- Tool execution occurs in Rails services under trusted tenant context.
- Tool results are structured, bounded, and returned to the model.
- The loop has strict maximum model rounds, tool calls, input/output size, and total elapsed time.
- Unknown tools, malformed arguments, repeated calls, rate limits, timeouts, and unavailable data fail safely.
- No business write operations are exposed in the prototype.
- Debug output may include provider/model, tool name, validated arguments, result summary, timing, and error category. Never expose private chain-of-thought.

#### Final response required

At completion, report:

- Issue ID and branch name.
- What was implemented and why.
- Exact files changed.
- Database migrations/grants/policy changes, if any.
- Tests actually run and exact results.
- Any tests that could not run and why.
- Known limitations or follow-up work.
- PR title and a concise PR description.

If blocked by a missing dependency, unclear contract, failing baseline, or a finding that invalidates the issue, do not guess or build a workaround that expands scope. Report the evidence and ask the project owner for a decision.

---

## 11. Definition of done for your Phase 2.1 foundation

Phase 2.1 is complete only when all of the following are true:

- A fresh local/test database can migrate and load its schema reliably.
- The assistant runtime has a secure, tenant-scoped access model.
- Groq can perform real tool calling through a provider-neutral contract.
- The Rails application validates and executes only allowlisted read-only tools.
- The model receives actual tool results and can make bounded follow-up decisions.
- Product descriptions, custom attributes, price, stock, variants, shop tone, language, and instructions are available to the assistant through the correct context/tools.
- Test Chat uses the new agent runtime and supports natural multi-turn follow-ups.
- Tests demonstrate correct behavior and cross-tenant isolation.
- Existing docs are updated to match verified implementation.
- The final PRs contain reproducible test evidence and no unrelated scope creep.

**Not a Phase 2.1 completion requirement:** Meta integration, production concurrency targets, order creation, courier/payment integrations, a separate vector database, long-term customer profiling, voice, or a full document-ingestion platform.
