# Team status

Read the [architecture](ARCHITECTURE_OVERVIEW.md), [agent entry instructions](../../PlugentBrain/AGENTS.md#plugent-task-entry), [run guide](HOW_TO_RUN.md), and [next tickets](OPEN_ISSUES.md#next-tickets-in-dependency-order). The [Main SRS](<../../plan/Plugent Main SRS by Team Pointfex.md>) is the draft product reference. The [team workflow](../../plan/team-workflow.md) describes review.

**Gate 1 Go was recorded on 10 December 2026** at `cbdff1f` on `pramit/plugent-gate1-phase1-handoff`. The independent Linux Mint run passed at `f498779a8875ef313f4e00194b41b5f83b067090`. The tester’s name was absent from the supplied report. Gate 1 closes the independent foundation boot check. Phase 1 contract sign-offs, acceptance, and integration into `dev` remain separate. [Decision and image evidence](../../plan/gate-1/GO-NO-GO.md) · [Phase 1 sign-off](../../plan/gate-1/API-DB-SIGNOFF.md)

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

| Capability | Implementation and evidence |
|---|---|
| #16 seller claims | Implemented on [PR #20](https://github.com/pointfex-hq/plugent/pull/20), updated with review fixes and awaiting review. Scripted tests verified multilingual direct chat (`কেমন আছেন?`, `"How do bees make honey?"`, greetings), normalized `color`/`colour` variant filtering, an exact ৳1900.00 variant price plus ৳60 fee under RLS, used sources and rejection of unsupported commitments. |
| Live Groq completion | Verified on `openai/gpt-oss-20b` via the opt-in Owner Test Chat smoke (`1/1` passed) and full Plugent RSpec run with live smoke enabled (`179/179` passed, 0 failed, 0 skipped). Switching the terminal prompt to plain-text directives resolved the Harmony JSON-channel empty-content failure without changing provider, model or admission checks. |
| #17 accepted context and final fact refresh | Blocked by #16 and the open [#15 checkpoint](https://github.com/pointfex-hq/plugent/issues/15). Phase 2.1 text history is available. Accepted selection and a final database re-read are pending. |
| #18 multilingual recommendations | Planned, blocked by #16 and #17. #16 supplies a narrow single-material match. Multi-candidate fit, corrections and language continuity await implementation. |
| #19 integrated MVP evaluation | Pending #16–#18, owner-approved evaluation configuration and a named fluent reviewer. The single-turn smoke uses the Rails test job adapter. A two-shop browser/worker flow and per-language human scores remain outstanding. |

#### Verification on the #16 branch

All runs used synthetic shops. After addressing the three PR #20 review findings (normalized `color`/`colour` variant filtering, multilingual general-conversation admission without hardcoded topic/vocabulary whitelists, and plain-text terminal directives to prevent Groq `openai/gpt-oss-20b` from routing JSON into its hidden Harmony commentary channel):

- Focused Plugent agent specs (4 files): **41 passed, 0 failed, 0 skipped**.
- Ordinary full Plugent RSpec suite (28 files): **178 passed, 0 failed, 1 opt-in live smoke skipped** (`179 examples, 0 failures, 1 pending`).
- Full Plugent RSpec suite with `PLUGENT_RUN_LIVE_GROQ_SMOKE=true` on `openai/gpt-oss-20b` (28 files): **179 passed, 0 failed, 0 skipped** (including the Owner Test Chat price `1750` and material `100% Cotton` smoke and usage reservation check).
- Changed-file RuboCop (11 Ruby files): **0 offenses**.
- Frontend Vitest (4 files): **17 passed, 0 failed, 0 skipped**.
- Rails eager loading (`zeitwerk:check`) and `db:abort_if_pending_migrations`: **passed**. [Commands, configuration and test scope](HOW_TO_RUN.md#verify-the-phase-22-evidence-path)

The Phase 2.2 evaluation is pending. Its approved gate requires zero foreign/private-data disclosures, zero invented critical business facts or commitments, and at least 80% of human-reviewed conversations scoring 4/5 or higher for naturalness. Record the reviewer and results separately for English, Bangla, Banglish, and mixed-language conversations. Use synthetic data and an approved Groq configuration for the live review.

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
