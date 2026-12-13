# Phase 2.4 combined candidate · 14 December 2026

> Dated snapshot. PR #58 subsequently closed #18. Later results are linked from team status. [Current status and evidence](STATUS.md#start-here)

Engineering verification only. The [freeze criteria](PHASE_2_4.md#independent-acceptance-and-freeze) remain open. No production traffic or owner decision.

## Scope and issue ledger

Application tree 84d3d41 on top of dev 153ce76. Local Docker Linux with Rails 8.0.5.2, PostgreSQL with pgvector, Redis and Sidekiq 7.3.10. Image ID prefixes respectively 2a5efd376789, 484e838076e0, 7f7d30b7fdd0 and the Rails image for Sidekiq. Encoder base 03f8bb8e12c6 with versioned source mounted. Operator was Codex, using fictional data.

| Issues | Implementation and checks | Result |
| --- | --- | --- |
| #4, #5 | PR #12. Fresh migration and separate Ruby schema reload each produced 7 Plugent tables, 88 columns and 17 policies. Schema and assistant context RLS specs plus restricted runtime probes. | Passed locally |
| #6, #7 | PR #12. Provider contract, adapter, router, orchestrator and tool registry specs cover malformed calls, switching, provider failures and bounds. | Passed locally |
| #8, #9, #10 | PR #13. Business tools, agent E2E, conversation memory, authenticated preview requests and real workers. | Passed locally |
| #11 | PR #13. One opt-in Groq smoke passed separately with openai/gpt-oss-20b. | 12 fresh cases still unscored |
| #15, #17 | PRs #21, #52, #53. Real Redis cancellation, duplicate and stale completion, session isolation, evidence refresh and policy change. | Technical checkpoint approved by owner and Member C as reported by owner. Live evaluation settings and reviewer still pending. |
| #16, #18 | PRs #20, #22 plus 5fc89e3 and 70b5817 from superseded #24 and #25. Terminal plan, direct reply and recommendation tests cover unsupported commitments, conflicting budgets, currencies and mixed scripts. | Scripted regressions passed. No new live provider comparison. |
| #19 | PR #23. Authenticated two-shop integration and scripted multilingual tests. | 0/12 human conversations reviewed |
| #27, #28, #33–#37 | PRs #29, #30, #43. Mapped import, visibility, knowledge publication, retrieval and 50-variant cases rerun in the suite. | Already closed |
| #44–#48 | PRs #52–#56. Replay eligibility, cancellation, recovery, frontend state and bounded diagnostics. | Closed |
| #3 | Merged 7f18c52 into the candidate. | Compatibility verified below. Accuracy still open. |
| #49, #50 | Local evidence below. | Target-host, independent datasets, named reviewer and formal decision remain open. |

Redis acceptance commits history exactly once for a running turn and current session version. Cancellation before acceptance wins. A later reset cannot reverse that commit. The PostgreSQL read is separate. Presentation rechecks eligibility and history from an invalid policy revision is excluded from subsequent context.

## Verification and reproduction

From PlugentBrain on a disposable test stack, run `bundle exec rspec spec/db/plugent_schema_foundation_spec.rb spec/services/plugent spec/jobs/plugent spec/requests/api/v1/accounts/plugent`. The combined run reported 261 examples, zero failures and one optional live smoke pending. The 38 Vue tests and ESLint passed on the unchanged #48 frontend. Changed Ruby files had 23 RuboCop findings confined to the two photo services, down from 26 in those services on 153ce76. The new runner passed RuboCop.

In test_chat_phase22_integration_spec.rb and agent_e2e_spec.rb, a greeting used zero tools and no sources. Product details and delivery fee used two tools for ৳1900 and ৳60 with item, variant and business setting sources. Correcting to white L returned ৳1800 with item and variant sources. A 1.5k budget selected Daily Cotton Panjabi at ৳1400. Direct promises without evidence were rejected.

### Worker exercise

Use an isolated Linux test database with the fixture creation role, a separate login with runtime grants and no RLS bypass, and isolated Redis. The script creates persistent test records, starts its own worker on a unique queue and uses scripted provider responses. Discard the stack afterward.

```sh
RAILS_ENV=test RAILS_MAX_THREADS=10 PLUGENT_DISPOSABLE_STACK=1 \
  PLUGENT_TEST_RUNTIME_ROLE=p49_runtime bundle exec ruby script/plugent_preview_candidate.rb
```

Two shops used CHECK-01 at ৳1347 and ৳2896. Each had 25 owner sessions. Two batches used five submission threads and five worker threads, polling after submission. Every successful turn required the expected price, one tool and a 25,000 micro-BDT reservation (2,500,000 across the 100 traces). All 100 completed within 30 seconds. Mean 13.29s, p50 12.85s, p95 15.42s. Three additional probes for provider_timeout, provider_quota and invalid_output produced the expected safe fallback with no sources.

This includes queueing and delayed polling. It does not measure 50 simultaneous HTTP clients. The mean exceeded the 10-second goal. Run the [target-host procedure](HOW_TO_RUN.md#phase-2-teammate-checks) separately and reconcile the ledger, worker timings, memory and restarts.

### Browser walkthrough

Built the unchanged dashboard with `vite build --mode test`. Used local Puma with PreviewTurnJob routed to Sidekiq, a restricted login, synthetic accounts and a scripted product lookup using the P205 SKU from the prompt. Ran the owner, staff and reset subset of script/plugent_p205_browser.cjs in Edge. The first worker boot failed when the test adapter override loaded too early. Applied the override to Puma only and restarted the worker with Sidekiq loaded.

At 1440px and 360px, create the same SKU at ৳650 and ৳820 in different shops. Ask for its price and expand sources. Both owners saw their own price and revision with no horizontal overflow. Foreign turn GET returned 404, staff POST returned 403, staff had no send button and New chat cleared the thread. No external requests or message, booking or order POSTs were observed. Import, hidden rows, variants, policy changes and cancellation used separate regression fixtures, not this browser session.

### Restore and photo rollback

Used `pg_dump -Fc` then `pg_restore -e` into a new database. Deleted six CHECK-01 rows on the restored copy, then restored the original backup into another empty database. Recovered all six rows (three at each price) and 17 policies. This covers the database only.

Run `python -m unittest test_encoder_server` from docker/plugent-photo inside the encoder environment. All eight tests passed. Using spec/assets/sample.png, switch center-v1 → center-white-v3 → center-v1 with matching clients and encoders. Run Plugent::IndexCataloguePhotoJob after each switch. The old vectors were excluded before rebuilding, original bytes survived and the exact image matched after rebuilding. Deploy the encoder and client together and reindex on upgrade or reversal. Empty queries clarify without a balanced retry.

The [older public benchmark](../../plan/evidence/phase2-answer-quality/public-photo-benchmark-20261211.md) failed with 79/120 positives and 84/120 false accepts. No independent v3 score is available. Require at least 102 hits and at most six false accepts, plus zero ineligible results. Keep the human language gate, independent photo gate, target-host test, complete restore rehearsal and owner decision open.
