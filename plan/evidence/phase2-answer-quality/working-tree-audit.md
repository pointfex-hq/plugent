# Phase 2 working-tree audit

## Checkout and commit plan

The audit started on `pramit/phase2-photo-acceptance` at `bcef23a2c17e740d98724204c156302948eb48eb` with an empty index and 49 pending paths, including four documentation edits. The branch contains `a1747a8` (Owner Test Chat), `180a6b1` (reply and routing fixes), and `c52d8f9` (letter-suffix SKU). Each `git merge-base --is-ancestor <sha> HEAD` returned 0 and `git merge-base <sha> HEAD` returned the requested SHA. No upstream is configured. The local tracking ref `origin/pramit/phase2-photo-acceptance` was `c52d8f9`, with 0 commits unique to that ref and 1 unique to the checkout. The separate primary worktree was on `pramit/plugent-gate1-phase1-handoff`. The Phase 2 checkout retained the branch name in the previous report. Remote state was measured from local refs.

Commit the four pending documentation edits with this Part 0 audit, sanitized evidence and link repairs. Keep the 45 implementation and test paths pending for the next reviewed part. Proposed commit order after review:

1. T1 Interpreter and confirmed context, with the P2-03 regression probe.
2. T2 versioned preview settings and Staff suppression.
3. T9 publication and T10 intake and retrieval. Split schema and controller hunks along feature boundaries where practical.
4. T3/T7 model contract and bounded reply candidate, with focused specs.
5. T4 comparison fixtures and scripts. Keep the existing live Gemini smoke test as test tooling. Keep the Groq adapter bundled with this audit in the isolated evidence runner until Part 1.

The disposition in each row is a proposed later commit unless it says Part 0. Split rows contain hunks from more than one ticket. Keep the Rails schema snapshot changes that load the two feature migrations and set their version. Drop any unrelated schema churn if present at staging. The audited schema diff had only those migration-related changes. No pending path was selected for discard. Coverage describes the previously tested combined working tree, not individual proposed commits. The [verification record](README.md#recorded-verification) lists the actual checks and known gaps.

| Pending path | Function and ticket | Coverage | Disposition |
| --- | --- | --- | --- |
| `PlugentBrain/app/controllers/api/v1/accounts/plugent/knowledge_controller.rb` | T9/T10 publication fields and suggestions endpoint | Publication, intake and Owner draft endpoint probes | Split |
| `PlugentBrain/app/controllers/api/v1/accounts/plugent/settings_controller.rb` | T2 settings validation, serialization and revision handling | Settings/policy probe | Commit with T2 |
| `PlugentBrain/app/controllers/api/v1/accounts/plugent/test_chat_controller.rb` | T2 scopes queue, read and poll to current policy | Policy probe, Owner API and job evaluation | Commit with T2 |
| `PlugentBrain/app/javascript/dashboard/i18n/locale/en/plugentSetup.json` | T2/T10 settings and intake review labels | Vue intake helper tests. Updated translated UI not walked through | Split |
| `PlugentBrain/app/javascript/dashboard/i18n/locale/en/plugentTestChat.json` | T2 suppressed preview message | Policy probe checks reason. Label display not directly tested | Commit with T2 |
| `PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/Setup.vue` | T2 settings and T10 Knowledge screen integration | Settings API and intake helpers. Integrated screen unverified | Split |
| `PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/TestChat.vue` | T2 suppression display and polling guards | Policy probe tests backend. Changed Vue path not directly exercised | Commit with T2 |
| `PlugentBrain/app/jobs/plugent/preview_turn_job.rb` | T1 confirmed-context entry, T2 policy gates, T7 candidate option | P2-03 context and M058, policy probe, provider evaluation | Split |
| `PlugentBrain/app/models/plugent/business_setting.rb` | T2 shop and channel policy configuration | Policy probe | Commit with T2 |
| `PlugentBrain/app/models/plugent/knowledge_entry.rb` | T9 applicability, publication and expiry | Publication probe | Commit with T9 |
| `PlugentBrain/app/services/plugent/assistant/conversation_state.rb` | T1 verifies and remembers context, replaces corrections | P2-03 context and takeover, M058 | Commit with T1 |
| `PlugentBrain/app/services/plugent/assistant/gemini.rb` | T3/T7 structured modes and T10 draft schema | Gemini boundary and contract specs. Live smoke unavailable | Split |
| `PlugentBrain/app/services/plugent/assistant/grounded_reply.rb` | T1 Interpreter integration, T9/T10 knowledge, T7 validation and rendering | Ordinary cases, focused specs and P2-03. Live Eid relevance failed | Split |
| `PlugentBrain/app/services/plugent/assistant/preview_turns.rb` | T2 stores policy revision with queued preview | Policy probe and Owner API | Commit with T2 |
| `PlugentBrain/app/services/plugent/assistant/retrieval.rb` | T1 current verified context and T9/T10 knowledge scope and body search | Ordinary cases and P2-03, publication/intake probes | Split |
| `PlugentBrain/app/services/plugent/assistant/router.rb` | T1 deterministic routing and T7 sales context | Ordinary cases and P2-03 | Split |
| `PlugentBrain/config/routes.rb` | T10 Owner suggestions route | Owner draft endpoint probe | Commit with T10 |
| `PlugentBrain/db/schema.rb` | T2 and T9 schema snapshot support for both migrations | Isolated migrate and Rails probes | Split by migration |
| `PlugentBrain/script/plugent_p203_probe.rb` | T1 delivery, variant, correction and tenant regression | 32 probe assertions | Commit with T1 |
| `docs/team/ARCHITECTURE_OVERVIEW.md` | T1 contract and answer-quality design | Documentation link and status audit | Part 0 |
| `docs/team/OPEN_ISSUES.md` | T1 sign-off and Phase 2 follow-up order | Documentation link and status audit | Part 0 |
| `docs/team/STATUS.md` | T1 sign-off and current verification status | Documentation link and status audit | Part 0 |
| `plan/02-ai-product-discovery.md` | Phase 2 work and acceptance sequence | Documentation link and status audit | Part 0 |
| `PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/KnowledgeIntake.vue` | T10 draft review, conflict and approval UI | Intake helpers tested. Real browser workflow unverified | Commit with T10 |
| `PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/knowledgeIntake.js` | T10 draft parsing, review and publish helpers | Vue intake helper specs | Commit with T10 |
| `PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/knowledgeIntake.spec.js` | T10 intake helper tests | Six passing helper cases | Commit with T10 |
| `PlugentBrain/app/services/plugent/assistant/interpreter.rb` | T1 typed deterministic routing | Interpreter spec, ordinary cases and P2-03 | Commit with T1 |
| `PlugentBrain/app/services/plugent/assistant/model_contract.rb` | T3/T7 validates bounded model output | Contract and grounded candidate specs | Commit with T3/T7 |
| `PlugentBrain/app/services/plugent/assistant/preview_policy.rb` | T2 enforces Owner, revision and shop eligibility | Policy and Owner endpoint probes | Commit with T2 |
| `PlugentBrain/app/services/plugent/assistant/tailored_reply.rb` | T7 renders approved facts in bounded prose | Tailored specs and real Groq reply comparison | Commit with T7 |
| `PlugentBrain/app/services/plugent/knowledge_drafts.rb` | T10 privacy and draft validation | Draft service, Owner endpoint probes. Real Groq split failed | Commit with T10 |
| `PlugentBrain/db/migrate/20261210100821_add_publication_scope_to_plugent_knowledge.rb` | T9 publication schema migration | Isolated migration and publication probes | Commit with T9 |
| `PlugentBrain/db/migrate/20261210101347_add_assistant_preferences_to_plugent_business_settings.rb` | T2 settings schema migration | Isolated migration and policy probes | Commit with T2 |
| `PlugentBrain/db/plugent/assistant_preferences_schema_v1.rb` | T2 shared migration and schema loader | Isolated DB setup and policy probe | Commit with T2 |
| `PlugentBrain/db/plugent/knowledge_publication_schema_v1.rb` | T9 shared migration and schema loader | Isolated DB setup and publication probe | Commit with T9 |
| `PlugentBrain/script/plugent_gemini_quality_smoke.rb` | T4 bounded fictional provider smoke | Ran and returned HTTP 503 and timeout | Commit with T4 |
| `PlugentBrain/script/plugent_owner_drafts_probe.rb` | T10 Owner authorization and fallback probe | Three passing checks | Commit with T10 |
| `PlugentBrain/script/plugent_quality_comparison.rb` | T4 local and candidate replay/shadow check | Two assertions and scripted comparison | Commit with T4 |
| `PlugentBrain/script/plugent_quality_intake_probe.rb` | T10 manual publication, body matching and SKU | Four passing checks | Commit with T10 |
| `PlugentBrain/script/plugent_quality_policy_probe.rb` | T2 authorization, revision, disable and takeover | Nine passing checks | Commit with T2 |
| `PlugentBrain/script/plugent_quality_publication_probe.rb` | T9 approved source, scope, privacy and expiry coverage | Eleven passing checks | Commit with T9 |
| `PlugentBrain/script/plugent_tailored_comparison.rb` | T4 comparison using a fake provider | Five factual checks per path | Commit with T4 |
| `PlugentBrain/spec/services/plugent/assistant/gemini_boundary_spec.rb` | T3 Gemini request and boundary coverage | Included in focused Rails run | Commit with T3 |
| `PlugentBrain/spec/services/plugent/assistant/grounded_reply_call_candidate_spec.rb` | T7 interpretation, call limit and fallback | Included in focused Rails run | Commit with T7 |
| `PlugentBrain/spec/services/plugent/assistant/grounded_reply_call_tailored_spec.rb` | T7 tailored reply integration and fallback | Included in focused Rails run | Commit with T7 |
| `PlugentBrain/spec/services/plugent/assistant/interpreter_spec.rb` | T1 action order, malformed input and scoped context | Included in focused Rails run | Commit with T1 |
| `PlugentBrain/spec/services/plugent/assistant/model_contract_spec.rb` | T3 strict output validation | Included in focused Rails run | Commit with T3 |
| `PlugentBrain/spec/services/plugent/assistant/tailored_reply_spec.rb` | T7 approved phrasing and unsupported-claim rejection | Included in focused Rails run | Commit with T7 |
| `PlugentBrain/spec/services/plugent/knowledge_drafts_spec.rb` | T10 source validation, private text and fallback | Included in focused Rails run | Commit with T10 |
