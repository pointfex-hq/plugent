# Phase 2.2 · Grounded agentic selling conversations

**Status** · The owner approved the phase allocation and the product and evaluation decisions below. PR #14 merged the specification into `dev` at `a9be291`. Issues #16–#19 are implemented across stacked PRs #20–#23 targeting `dev`; PR #20 (#16) is open for owner review, while PRs #21–#23 remain in Draft pending Issue #15 shared checkpoint sign-off (Member C + owner) and fluent human evaluation of `docs/P2_2_AGENT_FRESH_EVAL.json`. See [team status](STATUS.md#phase-22-implementation) for current SHAs, verification results, and open gates.

**Starting point** · `dev` at `9b5045f`, with PR #12 merged as `bcaea11` and PR #13 merged as `9b5045f`. Use the latest approved `origin/dev` when starting each issue. The [architecture](ARCHITECTURE_OVERVIEW.md) describes the merged system, the [status page](STATUS.md) records evidence, and the [runbook](HOW_TO_RUN.md) provides local commands.

## Why this comes next

At the planning baseline, the agent chooses read tools and handles bounded follow-up calls. Its final step accepts non-empty provider prose and attaches the sources accumulated during the turn. Consequently, a reply can include old prices from history, an unsupported claim, or an unrelated source. The existing tools and a small, well-seeded catalogue can already support a credible selling conversation. Fix claim grounding, conversational continuity, and recommendation behavior before increasing the range of seller inputs.

Plugent is an agentic conversational assistant for sellers. Product search is one capability within a conversation that can include greetings, casual talk, general knowledge, opinions, unexpected questions, and changing intent. In Owner Test Chat, the model chooses whether to answer directly, retrieve, make several reads, or ask a focused question. Give safe, low-risk general questions a natural answer in the current language and tone. Ordinary conversation should use zero shop tools when shop data is irrelevant. Keep general product knowledge distinct from facts about a particular seller's products.

The MVP covers one shop at a time, text in Bangla, English, Banglish and mixed language, current product and policy facts, a short follow-up sequence, and a small comparison or recommendation. Keep the Phase 2.1 limits, provider abstractions, read-only authorization, and photo path. Broader seller input formats and ranked candidate coverage move to 2.3. Full preview recovery and pilot operations move to 2.4. Live channels, business writes, payments, courier integrations and try-on are outside these phases.

## Shared implementation contracts

- **Tool and tenant scope.** Keep the four existing tools and `AssistantContext.for_owner_preview`. Model input, output, seller instructions and retrieved prose cannot grant capabilities or resolve a shop. Existing argument, deadline, result-size and per-attempt budget checks continue to apply.
- **Evidence and response.** Capture typed evidence only from successful, validated, account-scoped reads in this turn. Rails binds each opaque turn-local reference to the shop, record kind, record ID, revision, permitted field and value type. A variant reference includes both variant and parent identity. Rails checks the reference and renders authoritative values using the [P2.2-01 contract](#p22-01--ground-seller-claims-in-validated-tool-evidence). A matched candidate or history mention alone cannot authorize a current claim.
- **Preview interface.** Keep `POST /test_chat/turns`, `GET /test_chat/turns/:id`, `DELETE /test_chat/turns/:id`, and `GET /test_chat/usage` under the current account-scoped Plugent API. Preserve existing response fields and recognized outcomes, including `answer`, `clarify`, `safe_fallback`, `would_handoff`, and `suppressed`. Validate any internal terminal-plan format on the server. Keep evidence handles and proposed memory internal. Document additive public source fields if needed.
- **Accepted history.** Runtime may propose session state. Owner preview commits it only for an eligible, accepted turn. A cancelled, failed, suppressed or stale completion must not overwrite accepted context. Keep the current scope and TTL. Use Redis and the existing preview state mechanism.
- **Model and copy.** Keep provider-specific wire details in adapters. Use one bounded loop. Treat locale and brand voice as style preferences with explicit limits. The server can render critical amounts or approved policy passages while the model chooses the relevant facts and structures the conversation. Keep provider secrets, private seller data, and reasoning out of client diagnostics.
- **Implementation handoff.** Member A owns these issues. Before coding, read [repository instructions](../../PlugentBrain/AGENTS.md), the assigned issue and linked source on the current branch. Confirm prerequisite PRs and identify any changed interfaces. Use the existing endpoint, provider contract and test runners. Surface a mismatch to the owner before expanding scope.

## Owner-approved product rules

- Customer-facing replies show availability by default. Keep exact internal stock counts out of customer-facing assistant output. Preserve the distinction between available, out of stock, and unknown.
- When applicable shop policies conflict and the records do not establish a clear resolution, ask a focused clarification or indicate that owner confirmation is needed. Do not choose a policy on the model's authority or promise that someone has been notified.
- Clearly distinguish general product knowledge and opinions from verified facts about this seller. A recommendation about a shop item must cite the recorded attribute that makes it fit the buyer's stated need.

## P2.2-01 · Ground seller claims in validated tool evidence

**Suggested title** · `P2.2-01 Ground agent replies in current catalogue and policy evidence`
**Priority** · P0 · **Complexity** · L · **Dependencies** · Approved specification and merged 2.1.

### Context and objective

[Orchestrator](../../PlugentBrain/app/services/plugent/assistant/agent/orchestrator.rb) validates input tools but accepts raw final text. [TurnTrace](../../PlugentBrain/app/services/plugent/assistant/agent/turn_trace.rb) accumulates sources from every successful tool, even if the answer does not use them. The existing [TailoredReply](../../PlugentBrain/app/services/plugent/assistant/tailored_reply.rb) is evidence that server-owned slots can preserve exact values. Build a small terminal-reply contract for the agent so an authoritative statement can be tied to what Plugent actually read.

### Scope

- Validate a bounded terminal plan that proposes a direct general answer, an evidence-backed answer, one focused clarification, or an unavailable outcome. The model chooses tools and proposes the response mode. Rails admits the mode and maps it to the existing preview outcomes.
- For a seller claim, the model supplies a claim kind and typed evidence references. Rails resolves them against the current turn's evidence and checks ownership, record kind and identity, revision, field, expected value type, and eligibility. Check item/variant association. Reject fabricated or prior-turn references, tool errors and missing fields. Revision checks here bind the claim to the actual read. P2.2-02 adds the final re-read for concurrent edits and expiry.
- Build the entire seller-claim portion in Rails from validated values or an eligible published excerpt with its conditions intact. The model may select from server-owned phrasing options and order the validated facts. Reject free-form reply fields, literal prices or fees, and unrecognized fields in a grounded plan. Render prices, availability, material, fees, and discounts from typed evidence. Seller clarification and fallback use a bounded question or reason that Rails renders. Marketing benefits, reservations, delivery guarantees and staff promises cannot be added through a free-form field. Render recommendations only when recorded attributes support the selected item and stated reason.
- Keep natural model prose in a separate direct general-answer path. Server-side admission checks the request, relevant session context, and proposed reply for seller-specific or actionable content. A model-selected mode alone cannot admit direct output. Seller-related or ambiguous turns use the grounded, clarification or fallback path. General prose does not carry seller sources or establish seller facts. Fail closed if the distinction is unclear or a reply attempts a price, stock, fee, discount or commitment in the seller's voice.
- Cite only used records and preserve approved stock and policy rules. Keep known out-of-stock, unknown availability, and quote-only price distinct. An incomplete or empty search cannot establish that a whole shop lacks an item. An unsupported or invalid claim leads to focused clarification or a safe fallback.
- Reuse current tool responses and add only the minimal typed metadata needed for verified claims. Avoid a second model judge, generalized claims engine, search redesign, or new write tool.

### Acceptance and tests

1. Greeting, casual conversation, safe general knowledge, opinion, and an unexpected low-risk unrelated question receive direct answers without shop tools or shop sources. Asking what linen feels like can receive general advice. Asking whether this seller's panjabi is linen requires a verified product read. A combined price and fee question can use multiple reads.
2. Scripted tests reject foreign evidence, the wrong item or variant, a different revision, the same number used for the wrong field, a wrong value type, a prior-turn source, and a fabricated reference. Test a structurally valid grounded plan with appended prose such as “free delivery today,” and a direct-mode response saying “we still have it and I'll reserve it.” Neither reaches the customer.
3. A valid seller claim renders the authoritative value and cites only the used sources. Unknown stock stays unknown and an internal count stays out of the reply. Conflicting policies produce clarification or owner confirmation. A published offer retains verified conditions. An unsupported recommendation benefit or reason is rejected.
4. Unit-test plan admission, evidence validation and Rails rendering. Extend [orchestrator specs](../../PlugentBrain/spec/services/plugent/assistant/agent/orchestrator_spec.rb) and the real RLS [E2E specs](../../PlugentBrain/spec/services/plugent/assistant/agent_e2e_spec.rb). Preserve provider errors, tenant isolation, private-field exclusions, photo routing, budget rejection and loop limits. Live calls are optional for this issue.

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

1. In one authenticated session, “show me a panjabi,” “black ta?”, “L ache?”, and “dam?” resolve the intended item and variant when uniquely supported. Switching to white clears the black variant. Changing intent to a generic question can receive a direct answer without inheriting the old product as its subject. Ambiguous variants ask one question.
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
2. An open-ended or underspecified gift request produces one useful question or an explicitly conditional suggestion. A product correction replaces the prior recommendation context. Informal spelling and mixed references such as `PNJ-204-এর black L` preserve the intended item and variant. A terse Banglish follow-up keeps the established language, and explicit Bengali-to-English and English-to-Bengali switches take effect while the seller's tone stays consistent.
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
- Use synthetic shop data and an owner-approved Groq configuration for the opt-in live review. Record model, limits, commit, fixture and actual result. Mark the live run pending or skipped if the approved configuration is unavailable. Keep human language review and automated regression results separate.
- Keep the Phase 2.1 manual baseline separate. Do not use its case count or historical results as a 2.2 score. Production load and deployment readiness belong in 2.4.

### Acceptance and tests

1. Relevant RSpec and Vitest suites plus changed-file lint pass. Use existing restricted-role tests and a real Redis case for accepted-turn behavior. If an issue adds a schema change after owner review, run fresh migration and schema dump/load on separate databases.
2. Integrated assertions require exact price/material and typed availability, current source references, zero tools on selected direct turns, and expected safe behavior on malformed plans, foreign/private inputs and a controlled provider failure. Verify the daily reservation through the usage endpoint.
3. Evaluate English, Bangla (Bengali), Banglish, and mixed-language conversations separately. Report the reviewed count, count scoring at least 4/5, and critical-failure count for each. Have a fluent reviewer score full conversations for naturalness on a 1–5 scale, considering register, personality consistency, language switching, informal spelling, mixed-script references, short follow-ups, and the quality of clarifications and recommendations. A 4 should read naturally in the requested language with only minor wording issues.
4. The owner-approved gate is **zero foreign/private-data disclosures**, **zero invented critical business facts or commitments**, and **at least 80% of human-reviewed conversations scoring 4/5 or higher** for naturalness. Record the reviewer and per-conversation score and verdict, the aggregate numerator and denominator, and the separate language results. Keep the gate pending until the actual review is recorded.

### Conversation coverage

| Scenario | Expected observable behavior |
| --- | --- |
| Greeting and casual talk | “Assalamu alaikum, kemon achen?” gets a natural acknowledgement in the established language and seller tone with zero shop tool calls. |
| General knowledge | “Why does the moon look bigger near the horizon?” gets a brief general explanation with zero shop tool calls and no shop-related redirection. |
| Opinions and suggestions | A general outfit opinion is framed as general advice. A recommendation for a specific shop item uses relevant recorded attributes and a verified fit to the stated need. |
| Unexpected or unrelated | A harmless question can receive a direct answer. A question beyond safe or supported knowledge gets concise uncertainty or a safe boundary, without an irrelevant catalogue search. |
| Open-ended and ambiguous | “Suggest something for my sister” invites a focused clarification or a conditional suggestion. “The other one” asks which item when several remain plausible. |
| Unknown seller fact | An unrecorded sizing detail, missing stock, or conflicting delivery policy produces honest uncertainty, clarification or a request for owner confirmation. |
| Corrections and changing intent | Switch product and variant on correction, move from a general question to one or several reads for a shop request, and return to direct conversation when shop data is irrelevant. |
| Multilingual continuity | Across conversations, cover natural Banglish, Bengali/English switching, mixed-script references, informal spelling, and `dam?`, `black ta?`, and `L ache?`. Assess tone and useful clarification or recommendation on the entire exchange. |

**Documentation** · Update [status](STATUS.md) with exact evidence and [runbook](HOW_TO_RUN.md) only where verification or configuration changes.
**PR evidence** · Record exact test results, redacted case outcomes and trace summaries, provider smoke status, manual review status, and any rollout blocker.

## Merge sequence and review

Submit separate draft PRs targeting `dev`. Land 01 before changes that rely on its terminal reply and evidence contract, then 02 and 03. Finalize 04 on the integrated candidate. Feature branches do not need to wait for Member B's broader retrieval or Member C's operator features. Ask the owner to review scope changes before implementation when a dependency cannot be met using today's tools.

Each PR describes its base SHA, affected files and interfaces, compatibility and migration impact, automated and live results, and remaining risks. Changes to shared boundaries belong in [architecture](ARCHITECTURE_OVERVIEW.md) and the appropriate API or runbook page so the next coding agent can use the merged contract. The owner reviews, tests and merges each PR.

## Owner decisions before implementation

- Grant final specification approval and confirm the Groq model/configuration and reviewer for the synthetic live evaluation.
- Review the shared preview completion seam before implementation touches the worker and turn store.
- Keep real customer data and pilot admission out of the acceptance claim until account deletion, retention, provider controls and rollout gates are reviewed.
