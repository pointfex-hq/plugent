# Phase 2.2 · Grounded agentic selling conversations

**Status** · Proposed for owner review. Implementation begins after the owner approves the scope and merges this specification into `dev`. The issue IDs below are proposed titles and reference IDs for later issue creation.

**Starting point** · `dev` at `9b5045f`, with PR #12 merged as `bcaea11` and PR #13 merged as `9b5045f`. Use the latest approved `origin/dev` when starting each issue. The [architecture](ARCHITECTURE_OVERVIEW.md) describes the merged system, the [status page](STATUS.md) records evidence, and the [runbook](HOW_TO_RUN.md) provides local commands.

## Why this comes next

The current agent chooses read tools and handles bounded follow-up calls. Its final step accepts non-empty provider prose and attaches the sources accumulated during the turn. Consequently, a reply can include old prices from history, an unsupported claim, or an unrelated source. The existing tools and a small, well-seeded catalogue can already support a credible selling conversation. Fix claim grounding, conversational continuity, and recommendation behavior before increasing the range of seller inputs.

Make Owner Test Chat the first working surface. The model should decide whether to answer directly, retrieve, perform several reads, or ask a question. A greeting, acknowledgement, or low-risk general opinion can use zero tools. Seller facts require approved evidence. Recommendations should explain which recorded attributes fit the buyer's stated needs. Missing facts, conflicts and ambiguous references should remain visible to the customer. The app can answer a brief, low-risk off-topic question as general information or redirect politely when it falls outside the agreed preview scope.

The MVP covers one shop at a time, text in Bangla, English, Banglish and mixed language, current product and policy facts, a short follow-up sequence, and a small comparison or recommendation. Keep the Phase 2.1 limits, provider abstractions, read-only authorization, and photo path. Broader seller input formats and ranked candidate coverage move to 2.3. Full preview recovery and pilot operations move to 2.4. Live channels, business writes, payments, courier integrations and try-on are outside these phases.

## Shared implementation contracts

- **Tool and tenant scope.** Keep the four existing tools and `AssistantContext.for_owner_preview`. Model input, output, seller instructions and retrieved prose cannot grant capabilities or resolve a shop. Existing argument, deadline, result-size and per-attempt budget checks continue to apply.
- **Evidence and response.** Capture evidence only from successful, validated, account-scoped reads in this turn. A terminal reply may reference an opaque turn-local evidence ID and a supported field. The server resolves values and source records. A matched candidate or a record mentioned in history alone is insufficient for a current price, stock, material, fee or policy claim. Variant facts need variant identity and revision as well as their parent.
- **Preview interface.** Keep `POST /test_chat/turns`, `GET /test_chat/turns/:id`, `DELETE /test_chat/turns/:id`, and `GET /test_chat/usage` under the current account-scoped Plugent API. Preserve existing response fields and recognized outcomes, including `answer`, `clarify`, `safe_fallback`, `would_handoff`, and `suppressed`. Validate any internal terminal-plan format on the server. Keep evidence handles and proposed memory internal. Document additive public source fields if needed.
- **Accepted history.** Runtime may propose session state. Owner preview commits it only for an eligible, accepted turn. A cancelled, failed, suppressed or stale completion must not overwrite accepted context. Keep the current scope and TTL. Use Redis and the existing preview state mechanism.
- **Model and copy.** Keep provider-specific wire details in adapters. Use one bounded loop. Treat locale and brand voice as style preferences with explicit limits. The server can render critical amounts or approved policy passages while the model chooses the relevant facts and structures the conversation. Keep provider secrets, private seller data, and reasoning out of client diagnostics.
- **Implementation handoff.** Member A owns these issues. Before coding, read [repository instructions](../../PlugentBrain/AGENTS.md), the assigned issue and linked source on the current branch. Confirm prerequisite PRs and identify any changed interfaces. Use the existing endpoint, provider contract and test runners. Surface a mismatch to the owner before expanding scope.

## P2.2-01 · Ground seller claims in validated tool evidence

**Suggested title** · `P2.2-01 Ground agent replies in current catalogue and policy evidence`
**Priority** · P0 · **Complexity** · L · **Dependencies** · Approved specification and merged 2.1.

### Context and objective

[Orchestrator](../../PlugentBrain/app/services/plugent/assistant/agent/orchestrator.rb) validates input tools but accepts raw final text. [TurnTrace](../../PlugentBrain/app/services/plugent/assistant/agent/turn_trace.rb) accumulates sources from every successful tool, even if the answer does not use them. The existing [TailoredReply](../../PlugentBrain/app/services/plugent/assistant/tailored_reply.rb) is evidence that server-owned slots can preserve exact values. Build a small terminal-reply contract for the agent so an authoritative statement can be tied to what Plugent actually read.

### Scope

- Validate a bounded terminal plan that can answer directly for low-risk, non-shop conversation, use referenced evidence for a business answer, ask one focused question, or admit that the information is unavailable. Map internal decisions to existing preview outcomes. Keep tool selection model-driven.
- For grounded output, validate evidence references and supported fields for item/variant price, material, stock, delivery fee, and an explicitly published policy or offer. Build authoritative values from the tool payload. Preserve a policy's qualifiers when rendering it. If two applicable policies disagree and the current records lack a clear resolution, report uncertainty or ask a focused question.
- Keep direct output away from authoritative business statements, action promises and unsupported current or high-stakes advice. Use a conservative guard and safe fallback for detectable misuse. Unrestricted text cannot be mechanically proven claim-free. Critical fields should be rendered from validated data even when the model supplies conversational framing.
- Preserve the meaning of zero, unknown, quote-only and unavailable. Cite only records used in the answer. Reject malformed plans, invented source IDs, stale or wrong-kind evidence, and evidence returned as a tool error. Never interpret a successful empty result as proof that a whole shop lacks the requested item.
- Reuse current tool responses and add only the minimal typed metadata needed for verified claims. Avoid a second model judge, generalized claims engine, search redesign, or new write tool.

### Acceptance and tests

1. An ordinary greeting receives one bounded completion, zero business tool calls and no shop source. A question about material or price for a known SKU uses the product record and returns its exact values. A combined price and fee question can use multiple reads within the existing limits.
2. Scripted model outputs that invent a number, source, availability or staff promise fail safely. Covers same number with a different meaning, wrong item or variant, source from a prior turn, direct-mode claim with no evidence, invalid plan, and conflicting policies.
3. Published policy exceptions and conditions appear together when both are available. A clipped or conflicting passage cannot authorize a guarantee. Zero stock, unknown stock and quote-only price remain distinct in the response.
4. Add unit tests for plan validation and rendering. Extend [orchestrator specs](../../PlugentBrain/spec/services/plugent/assistant/agent/orchestrator_spec.rb) and the real RLS [E2E specs](../../PlugentBrain/spec/services/plugent/assistant/agent_e2e_spec.rb). Preserve provider errors, tenant isolation, private-field exclusions, photo routing, budget rejection and loop limits. Live calls are optional for this issue.

**Documentation** · Update the implementation boundary in [architecture](ARCHITECTURE_OVERVIEW.md) and the affected API note in [Owner Test Chat](../P2-01_TEST_CHAT_CONTRACT.md) if source serialization changes.
**PR evidence** · Show one direct turn, one two-tool answer with exact facts and cited sources, and one rejected unsupported claim. Include the commands and results for the focused and broader verification.

## P2.2-02 · Resolve follow-ups and refresh mutable facts

**Suggested title** · `P2.2-02 Preserve accepted product context and recheck facts across follow-ups`
**Priority** · P0 · **Complexity** · M · **Dependencies** · P2.2-01 evidence and reply contract.

### Context and objective

[AgentRuntime](../../PlugentBrain/app/services/plugent/assistant/agent_runtime.rb) reads bounded [ConversationMemory](../../PlugentBrain/app/services/plugent/assistant/conversation_memory.rb) and writes answer history before [PreviewTurnJob](../../PlugentBrain/app/jobs/plugent/preview_turn_job.rb) checks final eligibility. History is useful for language and intent but does not establish current price or stock. Keep just enough accepted state to interpret “L,” “the other one,” or “actually the white one” and verify mutable values before displaying them.

### Scope

- Retain a small server-validated product/variant selection, an unresolved clarification when needed, and the recent language signal. A selected reference must come from a visible record confirmed in the authorized session. Clear dependent variant and clarification state on correction or ambiguity. Never reuse old prices or fees from prior reply text.
- Revalidate used mutable evidence before accepting the turn through a bounded tenant-scoped read. Compare revisions and relevant eligibility, including current knowledge expiry and the selected variant. If the source changed during generation, return a safe uncertainty response. Do not restart the provider loop automatically. Treat a completed preview as a snapshot of the verified turn and re-read facts in later turns.
- Make the minimum coordinated change to the runtime and preview completion boundary so accepted history and typed context cannot be written by a failed, cancelled or suppressed turn. Use a consistent Redis completion check and atomic write for the accepted turn when both share the existing Redis instance. Reject a stale concurrent completion rather than silently replacing newer context. Member C reviews the small `PreviewTurnJob`/`PreviewTurns` seam before editing those files.
- Leave provider switches, retry/backlog management, database transcripts, persistent profiling, and wholesale frontend changes for later work.

### Acceptance and tests

1. In one authenticated session, “show me a panjabi,” “black,” “L,” and “dam?” resolve the intended item and variant when uniquely supported. A switch to white clears the black variant. Ambiguous variants ask one question.
2. A price change between turns is reflected in a new read. In-turn price or stock change, hidden product, changed variant, or expired policy prevents publication of the stale claim. Unknown stock remains unknown.
3. Cancel, disable or invalidate a turn before completion. Its proposed history is absent on the next turn. Multiple sessions and shops remain isolated. Concurrent and retried completions cannot commit the same turn twice or overwrite a newer selection.
4. Extend [runtime](../../PlugentBrain/spec/services/plugent/assistant/agent_runtime_spec.rb), [memory](../../PlugentBrain/spec/services/plugent/assistant/conversation_memory_spec.rb), and [preview job](../../PlugentBrain/spec/jobs/plugent/preview_turn_job_spec.rb) tests. Use real Redis for accepted-turn behavior and PostgreSQL RLS for changed record and foreign session cases.

**Documentation** · Record the memory commit point, expiration and stale-result behavior in [architecture](ARCHITECTURE_OVERVIEW.md) and the [preview contract](../P2-01_TEST_CHAT_CONTRACT.md).
**PR evidence** · Show a corrected selection, a changed price with a fresh read, and a suppressed turn whose content cannot influence the next reply.

## P2.2-03 · Recommend and compare products in natural conversation

**Suggested title** · `P2.2-03 Add grounded recommendations and short multilingual comparisons`
**Priority** · P1 · **Complexity** · M · **Dependencies** · P2.2-01 and P2.2-02.

### Context and objective

[BusinessTools](../../PlugentBrain/app/services/plugent/assistant/tools/business_tools.rb) can find candidates and verify details. [ShopPersona](../../PlugentBrain/app/services/plugent/assistant/shop_persona.rb) already supplies bounded owner guidance. The existing agent has no verified recommendation contract. Deliver useful suggestions with a clear reason linked to the buyer's stated preferences and recorded product facts.

### Scope

- Use the existing tools to answer “which one,” “something for my sister,” “better within this budget,” or “why is it more expensive?” Compare or recommend at most three verified candidates. Include the reason based on a stated constraint and recorded attribute. If the reason for a price difference is absent, compare known differences and say the seller's reason is unavailable.
- Treat an explicit spending cap and required size or availability as hard constraints. Quote-only, unknown stock and out-of-stock products must not be presented as proven within budget or available. When the candidate set is empty or incomplete, ask a specific question or say what could be verified.
- Carry the buyer's recent language across terse replies, honor explicit language changes, and apply shop tone without inventing commitments. Factual portions use the P2.2-01 path. Low-risk general advice and opinions can answer without tools and should read as general suggestions. Keep emergencies and staff/payment/refund decisions on deterministic policy paths.
- Use today's bounded search and published catalogue. Phase 2.3 improves candidate recall and broader intake. Avoid a recommender service, ranking model, inferred sensitive preferences, personal profiles or a promise to search the whole catalogue.

### Acceptance and tests

1. A three-product fixture includes an in-budget available item, a nicer over-budget item, and unknown stock. The response recommends a verified fit and gives one supported reason. A product comparison preserves variant, material, currency and stock distinctions.
2. An underspecified gift request produces one useful question or an explicitly conditional suggestion. A product correction replaces the prior recommendation context. A later terse Banglish follow-up keeps the conversation language, and an explicit language switch takes effect.
3. Tests cover no-match, incomplete search, quote-only, hidden and foreign candidates, and unsupported quality or price explanations. Extend the scripted agent E2E with Bangla, Banglish, English and mixed-language cases. Record a small synthetic provider comparison only as exploratory evidence.

**Documentation** · Update [architecture](ARCHITECTURE_OVERVIEW.md) with the shipped recommendation and clarification boundary, and [status](STATUS.md) with measured evidence.
**PR evidence** · Provide a short transcript showing a budget-based recommendation, a factual comparison and a correction. Include expected facts, returned source references, observed tool count, and the language-review status.

## P2.2-04 · Verify the integrated conversational MVP

**Suggested title** · `P2.2-04 Verify the grounded agent through authenticated Owner Test Chat`
**Priority** · P0 release gate · **Complexity** · M · **Dependencies** · P2.2-01 through P2.2-03 for final sign-off. Candidate inputs can be prepared earlier.

### Context and objective

The [Phase 2.1 fixture](../P2_1_AGENT_FRESH_EVAL.json) is prepared and unscored. A separate [live smoke](../../PlugentBrain/spec/services/plugent/assistant/live_groq_smoke_spec.rb) verified one Groq purchase-information question. Verify the completed 2.2 behavior as a product workflow, with provider variability and language review reported separately.

### Scope

- Run ordinary automated regressions and an authenticated Owner Test Chat flow with two fictional shops. Use the restricted runtime, real worker and Redis for representative lifecycle cases, and preserve independent photo checks. Exercise direct chat, multi-read factual answers, corrections, a recommendation, ambiguity, and an explicit safety or handoff boundary.
- Add scripted regression fixtures for actual failure modes. Keep a fresh synthetic reviewer set apart from development fixtures and previous holdouts. Capture per-case fact correctness, source support, tool choices, language continuity, clarifications, outcome, reservation and latency.
- Run a small opt-in live smoke against one configured provider if credentials are approved and available. Record the model, configuration and exact observed result. Live unavailability gets a separate status. A fluent reviewer should assess Bangla and Banglish before a naturalness claim.
- Keep the Phase 2.1 manual baseline separate. Do not use its case count or historical results as a 2.2 score. Production load and deployment readiness belong in 2.4.

### Acceptance and tests

1. Relevant RSpec and Vitest suites plus changed-file lint pass. Use existing restricted-role tests and a real Redis case for accepted-turn behavior. If an issue adds a schema change after owner review, run fresh migration and schema dump/load on separate databases.
2. Integrated assertions require exact price/material and typed availability, current source references, zero tools on selected direct turns, and expected safe behavior on malformed plans, foreign/private inputs and a controlled provider failure. Verify the daily reservation through the usage endpoint.
3. Release evidence distinguishes pass, fail, skipped and pending. The prescribed cases have zero foreign/private disclosures or unsupported critical seller facts. Record a measured naturalness result only after human review against the agreed rubric. A reviewer can reproduce every reported result from the stated SHA, fixtures, provider settings and commands.

**Documentation** · Update [status](STATUS.md) with exact evidence and [runbook](HOW_TO_RUN.md) only where verification or configuration changes.
**PR evidence** · Record exact test results, redacted case outcomes and trace summaries, provider smoke status, manual review status, and any rollout blocker.

## Merge sequence and review

Submit separate draft PRs targeting `dev`. Land 01 before changes that rely on its terminal reply and evidence contract, then 02 and 03. Finalize 04 on the integrated candidate. Feature branches do not need to wait for Member B's broader retrieval or Member C's operator features. Ask the owner to review scope changes before implementation when a dependency cannot be met using today's tools.

Each PR describes its base SHA, affected files and interfaces, compatibility and migration impact, automated and live results, and remaining risks. Changes to shared boundaries belong in [architecture](ARCHITECTURE_OVERVIEW.md) and the appropriate API or runbook page so the next coding agent can use the merged contract. The owner reviews, tests and merges each PR.

## Owner decisions before implementation

- Approve grounding and conversational continuity as Phase 2.2, with broader seller inputs and retrieval in Phase 2.3.
- Confirm the low-risk off-topic boundary, whether to show exact public stock counts or availability only, and how to handle conflicting policies until Phase 2.3 defines precedence.
- Approve one configured model for synthetic live tests, the Bangla/Banglish evaluation rubric and threshold, and the owner-reviewed shared preview completion seam.
- Keep real customer data and pilot admission out of the acceptance claim until account deletion, retention, provider controls and rollout gates are reviewed.
