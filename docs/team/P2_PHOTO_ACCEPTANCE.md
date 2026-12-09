# Phase 2 photo implementation and acceptance checkpoint

## Minified two-shop rerun · December 10, 2026

**The local combined walkthrough passed. Formal Phase 2 acceptance is still open.** Tested app revision `3e0ad7dc1078ada9bc85a993c2301e102228dd96` in image `sha256:1690f19ba81b31838bfa7674498e634f0a120b5c727ce6cbe70d9ebad57cc61d`. Build time was 129.07 s, including 50.76 s for the minified Vite dashboard. Edge loaded the production dashboard asset (`dashboard-B_kc5bRP.js`) at desktop and 360 px. The local pilot is on port 3372. The previously running Plugent demos on ports 3336 and 3368 were restarted after the run and both returned HTTP 200 on the login page.

Two failures were fixed. After Docker's graceful restart timed out, a forced Desktop stop and normal start restored the Linux engine. A 3 GiB Node heap then ran out of memory during minification. The late asset build argument keeps heap changes from invalidating cached dependency installs, and the 4 GiB heap succeeded. Fresh database setup originally tried to seed while the photo migration was pending. The schema snapshot now calls the same photo schema installer as the upgrade migration. The final image passed fresh `db:chatwoot_prepare` without a separate migration command.

```powershell
$rev = '3e0ad7dc1078ada9bc85a993c2301e102228dd96'
docker build --progress plain --build-arg "PLUGENT_REVISION=$rev" --build-arg 'NODE_OPTIONS=--max-old-space-size=4096 --openssl-legacy-provider' --build-arg 'PLUGENT_ASSET_NODE_OPTIONS=--max-old-space-size=4096 --openssl-legacy-provider' -f PlugentBrain/docker/Dockerfile -t plugentbrain:p2-photo-integration PlugentBrain
docker run --rm --network none --entrypoint cat plugentbrain:p2-photo-integration /app/.git_sha
```

| Check | Observed result |
| --- | --- |
| Separate Fashion imports | Pukurpar Casuals accepted and imported 2 DHK rows. Hillview Basics accepted and imported 3 CTG rows. Preview showed the expected image warnings, and nine gallery photos were attached afterward. |
| Combined Test Chat | The tan coat in DHK and the oxblood coat in CTG produced photo cards and catalogue references. The follow-up quoted the corresponding current price. Reset and assistant off/on worked in both viewport checks. |
| Text regressions | Payment proof entered the local human-check state. Both M058 turns returned their exact fixed reply, recorded zero model calls and suppressed the next sales message. The Banani DNCC fee came from each shop's updated settings. Unqualified Banani and borderline Gazipur asked for clarification without a fee. Temporary fee settings were restored. |
| Isolation and lifecycle | A DHK blue tee returned no match in CTG. Foreign account requests failed in both directions. Staff saw no send control and the Test Chat API rejected them. A previously indexed hidden item disappeared. A previously indexed archived item and its private photo disappeared from a cached result and the media endpoint. |
| Resilience | Invalid image bytes returned HTTP 422. Stopping the local encoder produced the safe name-or-SKU fallback. The encoder was restarted. No external destinations were attempted by the browser, and Rails and Sidekiq ran on the internal network. |
| Database and rollback | Under the non-owner runtime role, DHK saw 4 indexed references and CTG saw 5. Each saw zero foreign rows. A query without shop context saw zero image rows. A separate disposable database verified fresh schema, migration down and migration up with photo-column counts of 3, 0 and 3. This is migration rollback evidence. |

The run used the local scratch harnesses `smoke-final.cjs`, `delivery-final.cjs`, `verify-rls.rb`, and `rollback-probe.ps1` under `D:/Temp/plugent-phase2-photo`. The encoder container reported a peak memory counter of about 625 MiB. The focused live walkthrough was run. The full application suite, live Gemini, the candidate final photo set, and seven-day deletion through a production-equivalent backup restore were outside the verified results. Gate 1, the text holdout and its frozen evidence were unchanged.

### Team sign-off and remaining engineering

- **Track D and Orion** supply an independently collected and rights-cleared final photo set, keep answers separate from tuning, and approve the outcome against the planned recall, false-acceptance and zero leakage gates. The existing 4/8 surfaced development positives and 1/4 wrong-shop lookalike suggestions leave a matcher-quality gap for Track C to address.
- **Track B and the deployment owner** approve the buyer-photo retention and restore policy after seven-day deletion has been demonstrated across working copies and backups. The local archive result covers a catalogue reference and its attached vector.
- **Orion and the team** review the known mixed-message text gaps before release. The owner-facing photo usage view and broader photo quota checks remain engineering work. If the pilot uses live Gemini, the project owner verifies the quota and private credentials and the team reviews a separate provider smoke-test result.

## Previous checkpoint · December 9, 2026

December 9, 2026. Local branch `pramit/phase2-photo-acceptance`, based on `c0f41cc81996cb872487c043c2b54c2efca74537`.

| Ticket | Status | Evidence and remaining work |
| --- | --- | --- |
| P2-04 | Partial | Pinned CLIP encoded the gallery and development queries on Windows. The Rails indexer, existing tenant-protected image rows, PostgreSQL ranking and private preview are implemented. The migration, restricted-role query and worker lifecycle still need live verification. |
| P2-05b | Partial | Vue compilation passed for Photo Match Card and Test Chat. The upload, cards, current facts, reference display and preview cancel paths are implemented. Real desktop and 360 px checks are pending. |
| P2-06 | Blocked on runtime | The fresh minified build made it through Vite transform and stalled rendering chunks. Docker's Linux engine then returned HTTP 500 for version, inspect, stats and stop. The combined production walkthrough, fresh isolated per-shop import, real database checks and rollback are unverified. |

The Docker Desktop UI still reported running after the Linux API stopped responding. The private Python encoder image built successfully. A Windows bind mount produced ENOMEM while reading the weights. Moving the checksum-verified model into a read-only Docker volume got past that read and into ONNX Runtime initialization. The app image never completed. Existing environments were preserved, and Docker Desktop was not restarted while other projects were running.

## Development photo evidence

Ran the standalone development harness from `D:/Temp/plugent-phase2-photo/development.py` in the scratch Python environment with the pinned encoder. It read only the pilot gallery, development manifest and development cases. The harness used Pillow to transcode the inputs to WebP and applied the same worker preprocessing and model. It scoped the eligible reference list by shop in Python. This is encoder evidence rather than Rails, PostgreSQL or browser evidence.

- 17 images encoded, 9 references and 8 distinct development queries. Median encode duration 61.2 ms and maximum 77.0 ms on this PC. These measurements omit upload, Sidekiq and database latency.
- The expected product ranked first before thresholding in 8/8 positive queries. The provisional 0.80 minimum similarity and 0.04 gap surfaced it in **4/8**. Folded tees, the multi-object black tee and the cuff close-up were below the threshold.
- **1/4** development no-match rows crossed the similarity threshold. The tan coat's wrong-shop case suggested an eligible oxblood coat from the target shop. The UI is designed to label candidates as possible matches. The conservative shortlist false-acceptance measurement still counts that suggestion. No foreign SKU was returned by the standalone shop filter.
- The candidate final photos and answers were not opened, scored or used for tuning. That set has only one known positive according to the pilot manifest summary. The planned accuracy gates are still pending.

## Resume and team evidence

1. Recover Docker Desktop without deleting data. Build the production image from the current implementation SHA and verify the revision and minified browser assets.
2. Start the isolated pilot with [the local run guide](P2_PHOTO_LOCAL_RUN.md). Complete one Fashion preview and import per synthetic shop, then attach approved reference photos. The existing scratch harness `D:/Temp/plugent-phase2-photo/smoke.cjs` is a starting point for the browser walk. Run focused Ruby specs and verify restricted-role isolation, worker retries, stale index exclusion, cancellation, deletion and rollback.
3. Complete the text regression and photo walkthrough on the combined branch. Existing text evidence at `74657f3` remains historical. No live Gemini call was made in this photo run.
4. Collect independent, buyer-style phone captures of verified clothing. Prioritize pairs of similar polos or panjabis, separate lighting and viewpoints, and a second white printed top reference. Keep threshold tuning separate from the full independent photo evaluation.
5. Have a teammate freeze the implementation and assess the full photo set, including the recall and false-acceptance gates. Verify the seven-day deletion procedure, including persistence and backups, before using buyer photos. Owner-facing photo usage reporting and the broader test across separate shops are still open. [Design and metrics](P2-04_PHOTO_PLAN.md)
