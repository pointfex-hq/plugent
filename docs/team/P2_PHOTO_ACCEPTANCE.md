# Phase 2 photo implementation and acceptance checkpoint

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
