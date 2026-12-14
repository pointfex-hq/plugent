# Team status

The [v4 plan](../../plan/phase-2-improvements/README.md) is documented. @scoobydoosifat owns 2.5 ([#61](https://github.com/pointfex-hq/plugent/issues/61)). @Celestial-Pramit owns 2.6 ([#69](https://github.com/pointfex-hq/plugent/issues/69)). Wait for 2.5 integration and acceptance before starting 2.6.

## Start here

**14 December 2026 · Phase 2 is in Owner Test Chat. Acceptance and customer activation remain pending.** The last verified application baseline is [dev at a3ddc75](https://github.com/pointfex-hq/plugent/commit/a3ddc7562bd4e5bbc9dead70cafb4b1e78f540d1) from [PR #58](https://github.com/pointfex-hq/plugent/pull/58). Fetch current dev before branching. Use the assigned revision when reproducing a result.

**Reliable text replies for sellers are the priority.** Begin with [provider failure diagnosis and capacity planning](../../plan/phase-2-remaining.md). Keep the existing photo matcher optional for small development trials. Advanced visual architecture and collecting 1,500 images are outside the current work.

| Area | Integrated into dev | Still to prove |
| --- | --- | --- |
| 1 · Foundation | Gate 1 independent boot decision recorded | Check [contract approvals](../../plan/gate-1/API-DB-SIGNOFF.md) separately |
| 2.1 · Agent | Scoped read-only tools, bounded provider loop, Redis memory, Owner Test Chat | Fresh evaluation #11 |
| 2.2 · Conversations | Typed seller evidence, corrected selections, verified recommendations, budget fixes through #58. #16–18 closed | #15 technical checkpoint approved by the owner and Member C. Evaluation setup remains open. #19 has 0/12 human reviews |
| 2.3 · Seller data | Catalogue imports, variants and published knowledge through #43. #27–28 and #33–37 closed | Include these fixtures in combined verification |
| 2.4 · Preview | Recovery, replay, cancellation and bounded diagnostics. #44–48 closed | #49 integrated environment and recovery evidence, then #50 owner decision |
| 2.5 · Reliability | Stacked PRs A–G (`#62`–`#68`, PRs #81–#87) implemented and locally verified with scripted providers, real PostgreSQL 16 + RLS, and real Redis (awaiting sequential owner review/merge into `dev`) | Owner review/merge of PRs #81–#87; separate live paid provider console sign-off, `#49`, and `#50` remain pending |
| 3 and 4 | Planned channels, inbox and transaction workflows | No customer sends, orders or pilot authorization follows from preview tests |

### What passed and what failed

- [Latest checks](PHASE_2_QUALITY_CHECKS.md) cover 273 Ruby examples with zero failures and one optional smoke skipped, eight encoder tests and 11 clean Ruby files. The local scripted HTTP run completed 100/100 turns across 50 conversations with a 2.005 s mean first reply. The deployment host and real provider have not passed this test.
- The first live Groq development run hit quota on 7/12 turns. A paced Banglish retry grounded a recommendation, but the material follow-up returned HTTP 400. The precise cause is unknown. A paid plan alone cannot establish reliability.
- The development photo run found 19/24 positives and falsely accepted 7/20 negatives. Keep unverified suggestions out of purchase decisions. The [independent acceptance criteria](PHASE_2_4.md#independent-acceptance-and-freeze) still apply unless the owner records a scope change.

### Which document governs what?

| Question | Start with |
| --- | --- |
| What shipped and what remains? | This page, then [open work](OPEN_ISSUES.md) and the linked GitHub issue for live state and assignment |
| What does the code do? | [Architecture](ARCHITECTURE_OVERVIEW.md), [preview contract](../P2-01_TEST_CHAT_CONTRACT.md) and the code at the revision being tested |
| What should we build next? | [Remaining plan](../../plan/phase-2-remaining.md) and [four-phase roadmap](../../plan/README.md#four-phases). Proposals do not assign work |
| What is required for approval? | [SRS](<../../plan/Plugent Main SRS by Team Pointfex.md>), [decision log](DECISIONS.md) and [acceptance packet](../../plan/phase-2-acceptance/README.md) |
| How do I contribute? | [Workflow](../../plan/team-workflow.md), [runbook](HOW_TO_RUN.md) and [agent instructions](../../PlugentBrain/AGENTS.md#plugent-task-entry) |

## Historical verification records

The sections below preserve earlier results, ownership and pending items as recorded at those revisions. Use the summary above for current state. Never carry a score or approval forward to a different revision without evidence.

## Phase 2 T1 sign-off

Track D signed off T1 locally on `pramit/phase2-photo-acceptance` at HEAD `bcef23a2c17e740d98724204c156302948eb48eb`. Verification and review covered the six-file uncommitted working tree. The HEAD identifies the base commit. Track D reported no remaining T1 blockers.

- **Ordinary text.** All 152 cases passed with zero critical flags, zero provider calls, and zero verdict or reason-code differences against the accepted baseline and pre-fix T1 run.
- **Focused Rails.** All 38 examples passed. The standalone M058 probe passed, and the recorded Rails probe passed all 32 checks.
- **Owner Test Chat delivery.** The follow-up reused verified Rajshahi and read the updated fee of ৳145. A correction to Banani carried forward and the follow-up quoted ৳60.
- **Owner Test Chat stock.** The follow-up reused POLO-01 size M. Track D verified that both turns cited the same variant. The recorded Rails probe separately changed stock from 3 to 4 and verified that the follow-up read 4.
- **Lint.** The implementation run reported 145 RuboCop offenses across `grounded_reply.rb`, `router.rb`, and the Rails probe script.

## Phase 2 fictional answer-quality evaluation

The combined pending implementation passed 152/152 ordinary cases with zero critical flags, zero provider calls and zero verdict or reason-code differences. Focused Rails returned 62 examples with no failures, Vue returned 8/8, the Rails regression probe returned 32/32 and standalone M058 passed. These are prior isolated run results at the audited working tree. [Verification record and 49-path inventory](../../plan/evidence/phase2-answer-quality/README.md)

Gemini returned HTTP 503 and timed out on the retry. Groq passed the isolated Owner Test Chat smoke. Its reply candidate passed 6/7 factual checks against 7/7 on the local path. The remaining gaps are a merged draft from mixed Owner notes, an unrelated FAQ used for an Eid offer question, and repeated framing. Owner editing and publication worked through the authenticated API. The new Knowledge browser walkthrough and Bangla-speaking review remain open. The candidate is disabled for real customers. [Provider and workflow evidence](../../plan/evidence/phase2-answer-quality/README.md#provider-and-workflow-results)

The local Part 1 provider layer shares structured contracts across Gemini and Groq. The Groq smoke validated a reply, and Gemini's 503 returned the grounded local reply. Pilot billing, throughput and retention remain open. [Part 1 review evidence](../../plan/evidence/phase2-answer-quality/provider-layer.md)

## Phase 2 Parts 2–4 review

Rails now splits and screens Owner notes before the provider request and keeps one editable draft per original item. The browser walkthrough passed at desktop and 360 px. The fresh evaluation gave both the local and Groq paths 34 full, 17 partial and four failed conversations out of 55. Gemini failed its availability smoke. Shop activation remains off by default and the current quality evidence does not support a model-assisted pilot. [Fresh report and regression commands](../../plan/evidence/phase2-answer-quality/fresh-evaluation.md) · [Browser evidence](../../plan/evidence/phase2-answer-quality/knowledge-intake-browser/README.md)

## Phase 2 freeze

Application candidate `92187e0` on `pramit/phase2-photo-acceptance`. Local evaluation passed 55/55 conversations and recorded all required human, payment and emergency handoffs. The ordinary regression passed 152/152. Rails passed 93 examples, Vue passed 8/8, and authenticated Owner Knowledge and Test Chat passed at 1440 and 360 px. The reserved run scored 42/48. Four Bangla booking cases, one Banglish service-price case and one English staff request missed the expected outcome. Commit `0a289be` covers those behaviors with six new regressions and an independent restricted-database probe. The standard production Docker build and container smoke passed at `9372c6a`. Phase 2 acceptance still needs the teammate photo, language and target-host checks. [Commands and results](../../plan/evidence/phase2-answer-quality/fresh-evaluation.md#phase-2-freeze)

## Phase 2.1 agentic foundation (`P2.1-01` – `P2.1-08`)

Integrated into `dev` at `9b5045f`. [PR #12](https://github.com/pointfex-hq/plugent/pull/12) merged as `bcaea11`, followed by [PR #13](https://github.com/pointfex-hq/plugent/pull/13) as `9b5045f`. The verified integration tree ran 151 RSpec examples with zero failures and one opt-in skip, and 17 Vitest tests passed. RuboCop and Plugent ESLint passed in the integration review. The standalone foundation migration and combined candidate migration/dump/load were verified on isolated PostgreSQL databases.

- **Database & RLS (`P2.1-01`, `P2.1-02`):** Fresh `db:migrate` passes without duplicate delivery-fee column failures; `SchemaDumper` preserves all 10 Plugent schema helpers on `db:schema:dump` / `db:schema:load`; `plan/gate-1/phase1-runtime.sql` and `PlugentBrain/db/plugent/runtime_grants.sql` grant least-privilege column-level `UPDATE` on `plugent.catalogue_images` embedding columns; `PlugentAssistantRuntimeSchemaV1` and `Plugent::AssistantContext` (restricted strictly to verified `for_owner_preview` construction until Phase 3 channel identity resolution) enforce read-only tenant-scoped assistant reads under real `NOSUPERUSER NOBYPASSRLS` PostgreSQL roles; Compose configs (`docker-compose*.yaml`) use non-superuser runtime roles via `init-plugent-runtime.sh`.
- **Normalized provider, spend protection & bounded agent loop (`P2.1-03`, `P2.1-04`):** Provider adapters use model-specific rates and reserve estimated spend through the atomic Redis counter before each outbound attempt, including fallback attempts. `GET test_chat/usage` reports those reservations. The tool registry validates nested objects and arrays, rejects unknown keys and tenant identifiers, and limits dispatch to read-only tools. The agent bounds rounds, tool calls, and time and retains an owner-only trace.
- **Read-only tools, memory, persona & Test Chat (`P2.1-05` – `P2.1-07`):** Catalogue search and details limit customer-visible custom fields to `Plugent::Templates::DEFINITIONS` and variant options to public fields, including the supported `color` spelling. The knowledge controller honors explicit publication flags and retains defaults for omitted flags. Owner Test Chat uses bounded Redis conversation memory and a persisted assistant toggle. Photo matching retains its separate path.
- **Evaluation & limitations (`P2.1-08`):**
  - *Executed live Groq smoke:* On December 12, 2026, authenticated Owner Test Chat returned the synthetic catalogue price `1,750` and material `100% Cotton` via `get_product_details` on `openai/gpt-oss-20b`. The owner usage endpoint matched the exact Redis reservation for that turn. This was a separate opt-in run.
  - *Prepared evaluation fixture:* `docs/P2_1_AGENT_FRESH_EVAL.json` contains 12 fictional cases. The 12-case run and Bangla/Banglish naturalness review remain pending, and `live_eval_score` is `null`. [Manual procedure](HOW_TO_RUN.md#manual-verification-of-prepared-unseen-evaluation-cases-docsp2_1_agent_fresh_evaljson)

## Phase 2.2 implementation

The owner approved the phase allocation in the [architecture roadmap](ARCHITECTURE_OVERVIEW.md#phase-2224-ownership-and-integration) and the [Phase 2.2 product rules](PHASE_2_2_AGENTIC_CONVERSATIONS.md#owner-approved-product-rules). PR #14 merged the [specification](PHASE_2_2_AGENTIC_CONVERSATIONS.md) at `a9be291`.

The owner directed the original implementation merge into `dev` in order #20 → #21 → #22 → #23. The implementation baseline is `d0ff17a`. **Phase 2.2 acceptance and release readiness remain pending.** The owner integrated and verified both reference fixes on the combined candidate. The superseded draft fix PRs are closed, with their branches and technical findings retained.

| Capability | Implementation and evidence |
|---|---|
| #16 seller claims | [PR #20](https://github.com/pointfex-hq/plugent/pull/20) merged at `0fe96dd`. Adds typed seller evidence, variant filtering, and a direct-reply screen. Commit 5fc89e3 rejects the reproduced implied seller commitments. [Reference PR #24](https://github.com/pointfex-hq/plugent/pull/24) |
| #17 accepted context and final fact refresh | [PR #21](https://github.com/pointfex-hq/plugent/pull/21) merged at `2a9def9`. Adds typed context, evidence rechecks, and the atomic Redis completion and policy-revision history transition. Owner and Member C approved the [technical checkpoint](https://github.com/pointfex-hq/plugent/issues/15). |
| #18 multilingual recommendations | [PR #22](https://github.com/pointfex-hq/plugent/pull/22) merged at `b66eb90`. Adds evidence-backed recommendations and budget shorthand support. Commit 70b5817 adds regression coverage and requests clarification for conflicting caps. [Reference PR #25](https://github.com/pointfex-hq/plugent/pull/25) |
| #19 integrated MVP evaluation | [PR #23](https://github.com/pointfex-hq/plugent/pull/23) merged at `d0ff17a`. Adds authenticated Owner Test Chat regressions and a prepared 12-case human evaluation fixture. **0 of 12 conversations reviewed.** The named reviewer, approved Groq configuration, and acceptance evidence are pending. |
| Live Groq smoke | The implementation author reported that the synthetic `openai/gpt-oss-20b` smoke returned `100% Cotton` and `৳1750.00` from `get_product_details`, with the cited record and matching usage reservation. Independent live Groq verification is pending. |

#### Author-reported verification on the submitted Phase 2.2 candidate

The implementation author reported the following runs on `fa81366` using synthetic shops, PostgreSQL 16 with pgvector, isolated Redis, and Ruby 3.4.13. Independent verification of the full Rails suite, the separate Sidekiq worker with restricted PostgreSQL and real Redis, and the live Groq smoke remains pending on the corrected integrated candidate.

- **Real separate Sidekiq worker + Puma + restricted PostgreSQL role (`plugent_sidekiq_runtime`, `rolsuper=f`, `rolbypassrls=f`) + real Redis:** Authenticated two-shop Owner Test Chat flow verified zero-tool direct chat (`tool_calls: 0`, `sources: []`), multi-read facts (`৳1900.00`, `100% Cotton`, `৳60`, sources `[catalogue_item, variant, business_setting]`), Black L → White L correction (`৳1800.00`), `under 1.5k BDT` recommendation (`৳1400.00` fit, `৳1800`/`৳1900` excluded), cross-shop & private-note isolation (`safe_fallback`, zero leakage), cancel-before-acceptance (`POST 202` → `DELETE 204` → `GET 404`), policy-revision `1 → 2` follow-up with atomic rev-1 Redis purge, controlled HTTP `429` provider failure (`provider_quota`), `GET /usage` reservation (`372117` micro-BDT), and independent photo gating (`503 photo_encoder_unavailable`, with `PhotoMatches` isolation separately covered in `preview_turn_job_spec.rb`).
- **Full Plugent RSpec suite with `PLUGENT_RUN_LIVE_GROQ_SMOKE=true` on `openai/gpt-oss-20b` (30 files):** **204 passed, 0 failed, 0 skipped**.
- **Frontend Vitest (`app/javascript/dashboard/routes/dashboard/plugent`, 4 files):** **17 passed, 0 failed, 0 skipped**.
- **Changed-file RuboCop across Phase 2.2 Ruby files (excluding pre-existing untouched `create` lines in `preview_turns.rb`):** **0 offenses**.
- **Rails checks:** `zeitwerk:check`, `Rails.application.eager_load!`, `db:abort_if_pending_migrations` (no new migrations in Phase 2.2), and `git diff origin/dev...HEAD --check` all **passed**. [Commands, configuration and test scope](HOW_TO_RUN.md#verify-the-phase-22-evidence-path)

The Phase 2.2 human evaluation is **pending** (`human_review_gate.status: "pending"`, `reviewer: null`). Its approved gate requires zero foreign/private-data disclosures, zero invented critical business facts or commitments, and at least 80% of human-reviewed conversations scoring 4/5 or higher for naturalness across English, Bangla, Banglish, and mixed-language conversations. Record the named reviewer and per-language results in `docs/P2_2_AGENT_FRESH_EVAL.json` once the frozen candidate is scored.

## Evidence and what remains

December 11 local follow-up on `naim/local-phase2-setup-20261211`: reproduced 152 ordinary cases, 55 development conversations, 103 focused Rails examples, 12 Vue tests and 32 restricted-role probe checks. Normal Sidekiq completed 100/100 turns across 50 local conversations. Preview lifecycle, polling, photo scratch storage and acceptance-runner fixes are locally verified. Independent photo/language review and deployment-host acceptance remain open. [Full local audit and bug ledger](PHASE2_LOCAL_AUDIT.md)

| Feature | Proven scope and revisions | Remaining test or decision |
| --- | --- | --- |
| Phase 1 catalogue and isolation | Local create/list and tenant checks at `298bfec`, `ffc40f3`, `ab104dc`. Details, private images, variants, setup templates and Bangla CSV at `8c7012b`, `55e6296`. Local desktop, 360 px and restore at `81e4de8`. Teammate’s connected browser walkthrough passed on `c0f41cc`. | Collect named contract approvals, run the integrated staging walkthrough, and record the accepted integration SHA. [Phase 1 evidence](../../plan/evidence/phase1-progress.md) |
| Grounded text and rate fallback | The local production image at `c52d8f9` passed 152 ordinary cases and 31 focused Rails specs. The Owner browser replay covered the letter-suffix SKU, photo match and no-match, zoned delivery clarification, and payment preview. [Text verification](P2_RUN2_VERIFICATION.md) · [T1 sign-off](#phase-2-t1-sign-off) | Review the fresh misses, verify account plan and quota details, and complete Bangla-speaking review before any rollout decision. [Follow-up design](ARCHITECTURE_OVERVIEW.md#phase-2-answer-quality-follow-up) · [Build order](../../plan/02-ai-product-discovery.md#phase-2-answer-quality-follow-up) |
| Live Gemini | On the teammate’s `c0f41cc` smoke, one request returned HTTP 400, no live output completed, and verified stock was shown. Earlier controlled trials are recorded separately. | Capture the sanitized provider error, verify private project quota and rotation, and get a successful synthetic output through Plugent if the pilot enables a provider. [Run report](P2_RUN2_VERIFICATION.md) · [Provider limits](GEMINI_LIMITS.md) |
| Photo matching | Local encoder, shortlists, two-shop boundaries, usage controls and fallback demonstrated. All 68 controlled checks passed at `214159f` from eight source captures. Owner usage and private preview worked in the minified `b7a2772` build. | Freeze the build, catalogue, model and thresholds. An independent reviewer scores **120 known positives and 120 negatives** with ≥85% top-three recall, ≤5% false acceptance and zero cross-shop or ineligible results. Measure end-to-end latency, worker peak memory and queue latency on the target host under representative concurrency. [Photo design](P2-04_PHOTO_PLAN.md) · [Development evidence](P2_PHOTO_ACCEPTANCE.md) |
| Handoff | Local Test Chat demonstrated the waiting state, payment-proof handling and suppression after the M058 safety turn. `c0f41cc` has independent browser evidence for M058 at both widths. | Phase 3 needs live channel binding and delivery, real staff alerts and acknowledgement, takeover during an in-flight AI reply, explicit resume, timer races, and verified capabilities per channel. [Test Chat](TEST_CHAT.md) · [Phase 3](../../plan/03-meta-inbox-handoff.md) |
| Restore | `f039782` recorded the local upload, delete and backup rehearsal. `c77d95f` verified the restored worker returned `photo_expired` without cards and the deleted turn still returned 404 after replay. The rehearsal used a minified `b7a2772` image plus read-only overlays. | Repeat on the actual host, including its PostgreSQL, Redis, storage, snapshots, and logs. Reapply known deletions before serving a restore. Verify latency, memory, and free disk for the tested build. [Restore evidence](P2_PHOTO_STAGING_RESTORE.md) |
| Photo privacy | `b7a2772` separated transient image bytes and captions from the durable queue. `dd3a39b` redacted preview uploads from request parameter logs. Synthetic local restore could not recover expired bytes or captions. | Prove the target host excludes volatile media and scratch space from backups, verifies logs and legacy copies, and completes deletion and replay within seven days. Real buyer photos and hosted model processing still need approval for the chosen deployment. [Restore evidence](P2_PHOTO_STAGING_RESTORE.md) · [Operator checklist](P2_PHOTO_LOCAL_RUN.md) |
| Orders, bookings and pilot | Phase 4 design and SRS acceptance defined. | No integrated live order, booking, receipt or two-business pilot was verified in this review. Verify explicit confirmation, guarded stock/slot changes, deduplication, and recovery. [Phase 4](../../plan/04-orders-pilot.md) |

Start new work from `dev`. The Phase 2 review branch was `pramit/phase2-photo-acceptance`. Record the exact commit and image under test for each acceptance check. [Historical wording and DEV](MESSY_V2_DEV.md) · [Locked evidence](MESSY_V2_LOCKED.md) · [Changelog](CHANGELOG.md)
