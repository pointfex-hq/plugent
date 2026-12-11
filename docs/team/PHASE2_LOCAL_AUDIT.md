# Phase 2 local engineering audit — December 11, 2026

**Readiness update:** the later frozen public photo benchmark failed (79/120 hits, 84/120 false acceptances). Engineering fixes below remain verified, but Phase 2 photo quality is not acceptance-ready. [Current evidence and attempted improvements](../../plan/evidence/phase2-answer-quality/public-photo-benchmark-20261211.md)

## Scope and tested source

| Task field | Value |
| --- | --- |
| Starting commit | `22b12bddc9b1d70823a971ec1b000e04dfad1857` |
| Branch | `naim/local-phase2-setup-20261211` |
| Outcome | Grounded preview, photo lifecycle, isolation and acceptance tooling verified on this PC |
| Modules | Plugent assistant state, Owner Test Chat, photo Compose override and acceptance runner |
| Review | Local engineering verification; independent reviewer sign-offs remain open |

This report supersedes the earlier local verification gaps in [Naim's setup report](NAIM_LOCAL_PHASE2.md). The fixes are committed on this branch for acceptance. No GitHub issues were created, per the user's updated instruction. No shared branch or PR was modified. The [acceptance packet](../../plan/phase-2-acceptance/README.md) freezes the committed candidate and running images in an external receipt.

Pre-commit engineering image: `sha256:ee8bbec285b0f1f2498c40f52c5b4808ea1091c573ec4095cc4b1c0d1bc3d371`. That run used revision marker `22b12bddc9b1d70823a971ec1b000e04dfad1857-phase2-fixes`. The subsequent acceptance image is stamped with the full committed SHA; its exact image ID belongs in the preflight receipt rather than in this historical run record.

Compose project: `plugent-naim-phase2`. Dashboard: `http://127.0.0.1:3310`; Mailpit: `http://127.0.0.1:3812`. PostgreSQL is local Docker PostgreSQL 16 with pgvector. There is no cloud database connection. Tests use separate local scratch databases and a separate test Redis.

## Findings and fixes

The query-content follow-up starts at `4310c1ff725282b0d86cbc3cf7c400ad4ad27377`, owned locally in Track C's encoder/assistant modules. Scope is the two photo services, encoder, focused specs and this runbook; independent review remains unassigned. Changed-file RuboCop comparison adds no offenses: the two production files go from 24 legacy offenses to 23, and the new/changed focused specs have none. Those legacy style/complexity findings remain separate from the content fix.

| Finding | Reproduction and impact | Fix and evidence |
| --- | --- | --- |
| Blank or invisible pixels could produce product suggestions | Across three fictional shops, five of twelve caption-free HTTP requests containing only white, black, gray or transparent pixels returned cards. The encoder also discarded alpha, exposing hidden RGB values to inference. A v2 runtime check still falsely accepted one black input: WebP normalization introduced 256 level-one pixels into an otherwise black 512×512 image. Across 27 flat RGB palette inputs, codec artifacts reached a range of eight but spatial standard deviation stayed below 0.361. | Flat query crops and sparse codec noise are excluded using a per-channel spatial standard-deviation floor of 0.5; an empty feature list produces `photo_no_match` with no second inference or catalogue query. References are composited onto white and cannot index an uninformative view. The `center-white-v3` generation requires reindexing, including experimental v2 references; old vectors are excluded. Regression coverage includes the codec failure and a low-contrast content control. Candidate-specific normal-worker results belong in the external receipt. The broader visual quality failure remains open. |
| Bulk reference indexing exhausted encoder connection backlog | A new, score-blind public-image benchmark queued 120 reference jobs through normal Sidekiq. Only 64 indexed initially; the single-handler encoder's default five pending TCP connections caused connect timeouts and retry traffic with ten workers. A real socket probe failed on connection seven while the handler was busy. | The encoder now has a bounded backlog of 32, retaining single-request inference and existing client deadlines. The real TCP regression fails against the original server and accepts all twelve connections with the fix. Rebuild the encoder; model bytes, preprocessing and embedding version are unchanged. Full bulk recovery and benchmark results belong in the candidate's external receipts. |
| Preview conversation metadata never expired | Real Redis reported TTL `-1` for temporary Test Chat disclosure/handoff hashes. Each new preview session could leave another permanent hash. | Preview metadata and clarification hashes now get a 30-minute TTL atomically. Live handoff state retains its explicit-transition behavior. Four new real-Redis Rails specs pass. Pre-fix hashes in this exclusively fictional local sandbox were given a TTL with a guarded one-off cleanup; this is not a cleanup policy for live inbox state. |
| UI stopped waiting before the worker latency target | The composer polled only 48 times at 500 ms, approximately 24 seconds. A valid result arriving within the 30-second acceptance window could therefore appear as an error. | Bounded 90-poll wait, with generation checks before/after requests. Four new Vue tests cover late completion, reset, failure and exhaustion. In real Chromium, Sidekiq was paused for 25 seconds: the UI stayed pending, then displayed the grounded reply when the worker resumed. |
| Multipart photo scratch files used writable container disk | The photo override isolated Redis payloads, but did not configure memory-backed `/tmp` for Rails or Sidekiq. | Both services now mount a 128 MiB `/tmp` tmpfs. Docker runtime inspection confirms it; real photo upload, indexing, matching and deletion still pass. |
| Host acceptance setup failed at normal login throttling | The runner signs in 50 Owners from one IP, while the default login limit is five per five minutes. Previously the sixth HTTP 429 aborted setup. | Authentication respects bounded numeric `Retry-After`, retries at most three times and logs no credentials. Tests cover recovery, malformed headers and exhaustion. The runbook explains that cold authentication may take about 45 minutes before timed measurement. Rate limits remain enabled. |
| Caption/SKU lookup could inflate visual acceptance | The photo scorer accepted captions, while a known SKU in a caption can bypass image inference and still return `photo_candidates`. | Independent visual cases now reject nonempty captions before authentication/upload. A regression proves caption-assisted results cannot enter visual scoring. SKU/caption checks remain separate product workflows. |
| Incomplete photo sets could finish with process exit zero | A partial photo set could produce a false summary while the process still reported success. A shell/CI caller could mistake that for a passed gate. | The runner validates all cases before any login/upload, requires exactly 120 positives and 120 negatives, and exits nonzero for every failed acceptance result. Regression tests cover incomplete/unbalanced sets and wrong-shop candidate failures. |
| Focused frontend lint had eight blocking errors | Catalogue field markup, literal photo currency text and preview polling violated the existing rules. | Field markup was normalized, currency uses the existing translation path, and polling was extracted with regression coverage. Focused ESLint reports zero errors; 38 existing warnings remain, principally dynamic translation keys and template formatting. |

## Personally reproduced checks

| Check | Actual result |
| --- | --- |
| Ordinary text regression, provider keys unset, restricted runtime role | 152/152 rows passed; zero critical flags; zero model calls |
| Published development conversation fixture, local path | 55/55 conversations, 110/110 turns fully passed; zero critical flags or model calls |
| Focused Rails services | 103 examples, zero failures |
| Focused Vue tests | 12 tests across three files, all passed |
| Acceptance runner tests | Seven Node tests passed, including strict dataset/eligibility gates |
| Existing restricted-role Rails probe | 32/32 checks passed, including current prices, variant corrections, delivery corrections, Staff denial and takeover |
| Direct PostgreSQL RLS probe | Absent tenant context read zero rows; own read succeeded; foreign read returned none; foreign insert raised PostgreSQL insufficient privilege |
| Ruby lint on changed service/spec | Two files, zero offenses |
| Frontend lint and formatting | Zero lint errors (38 warnings); changed frontend files pass Prettier |
| Production image | Engineering image built and verified above; committed acceptance image is verified by the preflight receipt |
| Browser late-result regression | Real production UI remained pending after 25 seconds and displayed the result after normal Sidekiq restarted |
| Photo lifecycle through real HTTP and Sidekiq | Caption-free indexed product found; an unrelated generated noise image returned `photo_no_match` with zero cards; other shop returned no candidates; hiding a product removed it from an existing result; deleting its reference prevented its old card returning |
| Provider secret check | Supplied provider keys are absent from tracked and new repository files; private environments remain outside Git |

The 55-conversation development fixture is published development evidence, not a fresh independent holdout. Locked and reserved fixtures and historical scores were neither changed nor rerun.

## Local worker load result

Normal Sidekiq processed 100 turns across 50 concurrent fictional Owner conversations and two shops with the same SKU and different verified prices. All 100 replies had the correct shop price; no conversations failed.

- Mean first reply: **1,866 ms**.
- End-to-end p50 / p95: **1,469 / 2,619 ms**.
- Replies within 30 seconds: **100/100**.
- Queue timing from 100 actual job-start logs: mean **318.4 ms**, p95 **861.7 ms**, maximum **894.8 ms**.
- Sampled memory peaks during the run: Rails **453 MiB**, Sidekiq **543 MiB**, encoder **357.2 MiB**, PostgreSQL **174.4 MiB**, Redis **11.68 MiB**. These are samples, not a continuous kernel memory maximum.
- Rails and Sidekiq reported zero crash restarts. Worker stop/start for deletion and delayed-response tests was deliberate and separate.

The load/restore run used image `sha256:b4145432340278fd00433fae56532386744c27a2d4f1738f3cadfef5a6efd59c`. The subsequent engineering image is listed above. The conversation-state service, preview job and UI polling source hashes were compared between those containers and matched; the updated photo tmpfs override was active during the load and recovery checks. The load harness reused valid synthetic sessions issued by the normal User token method and validated them through `/api/v1/profile` before measurement. It exercised normal authenticated preview routes and normal queued jobs; it did not benchmark password login. This avoided a 45-minute cold-login setup. The shipped acceptance runner still uses normal login with throttle handling.

This is this PC's capacity evidence. It does not establish the capacity of an unspecified deployment host.

## Local photo backup and recovery

Sidekiq was paused while two real multipart photo turns were queued. Before deletion, backups captured the durable Redis queue, PostgreSQL and native storage. One turn was cancelled through HTTP: DELETE returned 204 and subsequent GET returned 404. The source worker then resumed.

PostgreSQL was restored with `pg_restore --exit-on-error` into `plugent_restore_naim`. Redis was restored into `plugent-naim-restore-redis`, native storage into a fresh volume, and temporary photo Redis started empty. A known deletion receipt was replayed before starting `plugent-naim-restore-worker` with the ordinary Sidekiq command. The deleted turn remained `turn_not_found`. The other restored turn completed with `photo_expired` and no cards. Restored Sidekiq was stopped after verification; recovery data remains available for inspection.

| Backup | SHA-256 |
| --- | --- |
| Durable queue RDB | `950a3c69e2f8d727d79b3aeb9e8e895739dbe77467334992a0287af120c4e50a` |
| PostgreSQL custom dump | `2df0239b6598e0ad6e3d958640342daafd20e23a3481f23b0f0d4e1db1c82323` |
| Native storage tar | `abb1515f8884dabe992aad6dbb94ac119723d1eddd135c835e50a3162cd03f16` |

Volatile photo Redis reports snapshotting disabled and AOF disabled. It is excluded from the backup set. This rehearsal checks local cancellation, consumption and missing-byte recovery; it does not certify an external host's snapshots, old backups, logs or seven-day deletion procedure.

## Reproduction and remaining acceptance

Private inputs, logs, credentials, backups, source checksums and browser runners are under `~/.local/state/plugent-naim-phase2/`. Use its `compose` helper to inspect or stop this project. `fix-source-manifest.json` records hashes for the working changes. No credentials or buyer media belong in committed evidence.

`language-samples.md` in that private directory contains 25 actual Bangla/Banglish/mixed prompt-and-reply samples with review explicitly pending. The guarded local cleanup expired 14 pre-fix synthetic preview hashes. The restore worker is stopped; the normal application worker remains running.

Repeat focused suites from `PlugentBrain` with `bundle exec rspec spec/services/plugent` in the prepared scratch environment and `pnpm exec vitest run app/javascript/dashboard/routes/dashboard/plugent`. From the repository root run `node --test plan/evidence/phase2-answer-quality/runners/verify-preview.spec.cjs`. Ordinary and development conversation runners remain documented in [How to run](HOW_TO_RUN.md).

The local engineering checks above are complete. **Full Phase 2 acceptance remains open** for the following inputs:

| Required input | Who supplies it | Evidence that closes it |
| --- | --- | --- |
| Independent 120 positive + 120 negative photo captures, eligible catalogue manifest and reviewer | Product owner and independent photo reviewer | Freeze the application, references, model and thresholds; run the caption-free photo scorer; independently confirm at least 102 top-three hits, at most six false acceptances and zero invalid candidates |
| Bangla/Banglish language review | A named Bangla-speaking reviewer | Assess saved samples plus newly worded two-turn cases for correctness, naturalness, corrections, clarification and handoff |
| Chosen deployment host and its backup/log policy | Deployment owner | Repeat the normal-worker load and deletion/restore checks on that host, inventory legacy copies, and approve seven-day deletion/restore receipts |
| Optional model pilot approval | Product/deployment owner | Verify provider billing, quota, data controls, key rotation and rollback; local key smoke is not provider-console approval |

Phase 1 contract approvals, Phase 3 live inbox delivery/notification and Phase 4 confirmed orders/bookings/receipts remain separate gates. No missing independent input was replaced with a synthetic accuracy claim or an automated human sign-off.
