# Phase 2 photo implementation and acceptance checkpoint

> Engineering evidence only. Independent acceptance is pending. [Current status and evidence](STATUS.md#start-here)

## Controlled lighting and crop rerun · December 10, 2026

The original search and both similarity cutoffs (0.77 and 0.67 with a
matching caption colour) are unchanged. When that search yields no
acceptable card, the local encoder tries bounded channel balancing and
slightly wider crops. The retry uses the same shop scope and caption
constraints. Visual colour conflicts still use the actual query photo.
Neither gallery vectors nor frontend assets changed.

| Controlled development result | Before | After |
| --- | ---: | ---: |
| Original positives | 10/10 after retry | 10/10 |
| Warm-light positives | 8/10 | 10/10 |
| Centre-crop positives | 9/10 | 10/10 |
| Neutral-frame positives | 10/10 | 10/10 |
| No-match cases without product cards | 24/24 | 24/24 |
| Ambiguous cases without product cards | 4/4 | 4/4 |

The recovered cases were the warm-light black tee in CTG and the warm-light
and cropped tan cuffs in DHK. All 68 case/shop/condition IDs were unchanged.
DHK passed 32 checks and CTG passed 36. Median service time increased from
623 ms to 717 ms and p95 increased from 922 ms to 1,208 ms on this run,
including upload normalization and shop ranking. The old original image
timeout passed on a separate retry and is not counted as a matching miss.

The pilot is running app revision `214159f88ac1035f479dbdd892666c03a363726d`.
The rerun used the same two isolated shops and separate benchmark usage
counters, so it did not consume the demo's normal photo quota. The three
focused spec files passed 13 examples. Evidence is in
`D:/Plugent-Photo-Workspace/controlled-development`. The transforms reuse
eight source captures and do not establish independent photo accuracy.
Gate 1 and the reserved photo and text evaluations were untouched.

## v3 intake review · December 10, 2026

Tested app revision `cffead304cd07e952e0540e341ffa428f8ea957f` on the existing
isolated minified pilot. `D:/Plugent-Photo-Pilot-v3` has six reserved SKU
rows with blank identity and variant evidence, zero reference photos, and
one labeled development photo. The apple JPEG matched its manifest hash,
decoded at 2976 × 3968 and contained no EXIF entries. The original creator
released it under CC0. [Source and permission](https://commons.wikimedia.org/wiki/File:Apple_on_red_background.jpg)

| Live check before changes | Result |
| --- | --- |
| DEV-C001, DHK at 1440 px | No match, no product cards, no rank. Browser observed the result after 2.95 s including upload and polling. |
| Same photo, CTG at 360 px | No match, no product cards, no rank. Browser observed the result after 3.44 s. This is an extra cross-shop check of the same capture. |
| v2 development regression | All 8 expected products surfaced. Four labeled no-match cases showed no cards. Both caption-free wrong-shop coat checks stayed negative and both in-shop coat checks matched. |
| Minified v2 browser regression | Both sizes passed localized photo replies, authorized private image cards, current price follow-up, reset, off/on, payment handoff and M058. The walkthrough also verified malformed bytes, foreign and Staff denial, already-indexed hidden and archived items, and the name-or-SKU fallback when the encoder stopped. |
| Focused Rails specs | 12 examples, zero failures. |

There was no failing matcher case to fix, so the application and v3 pack
are unchanged. The two apple checks represent one unrelated negative
capture tested against two active v2 catalogues. Importing the unverified
v3 placeholders would create ungrounded product records. v3 garment
matching, lighting, capture independence, and near-lookalike coverage are
blocked until the team adds real references and buyer-style queries.

Observed localized photo reply excerpts were “ছবির সঙ্গে মিল আছে। কোন পণ্যটি
খুঁজছেন।” and “Chobir sathe mil ache. Kon product ta khujchen?” Both browser
runs recorded zero attempted external destinations. One regression retry hit
the normal login rate limit and passed after the window reset.

**Five-minute local demo:** open the existing pilot at
`http://127.0.0.1:3372/app/login` with the private synthetic Owner logins.
Upload the v3 apple in each shop and check the clarification without
cards. Upload the v2 tan coat in DHK, then in CTG, and compare their
match and no-match replies. In DHK, choose the photo card and ask the
suggested follow-up about price to see current catalogue facts.

**Teammate checklist:** once Orion shares the local review branch, verify
that the tested code is `cffead3` and use the [photo setup commands](P2_PHOTO_LOCAL_RUN.md).
Start two isolated Fashion shops, confirm the verified v2 imports in the
local sandbox, attach approved reference images, and repeat the five-minute
demo. Record the SHA, browser sizes, observed cards, and any failed check.
Leave the v3 slots empty until their identities are verified. On a fresh
PC, use the documented minified build command below and the restricted
runtime role. No production go-ahead follows from this developer review.

**Reviewer custody:** the folder README identifies the files in
`reviewer-templates/` as templates. Their contents were left unopened.
Assign a reviewer to copy the templates into their own private folder
with the independently captured final images and answers. Keep those
files outside development access until the matcher, catalogue and
thresholds are frozen. Buyer-photo retention and deletion through backup
restore remain open before using real buyer photos.

## Caption-free coat check · December 10, 2026

With no caption colour available, matching now checks whether the query photo
and the shortlisted catalogue reference show strongly different warm hues.
The check uses a small central sample and abstains if either photo has too
little usable warm colour. It can veto a shortlist entry after shop-scoped
ranking. It cannot add a match. The gallery vectors, encoder,
database schema and minified frontend assets were unchanged.

| Live development check | Before | After |
| --- | ---: | ---: |
| In-shop caption-free coat matches | 2/2 | 2/2 |
| Opposite-shop caption-free coat photos that surfaced a suggestion | 2/2 | 0/2 |
| Expected SKU surfaced in the original development positives | 8/8 | 8/8 |
| Original labeled no-match rows with any suggestion | 0/4 | 0/4 |

The uncaptioned tan coat photo returned `P2-DHK-TAN` in DHK and no match in
CTG. The uncaptioned oxblood photo returned `P2-CTG-OXB` in CTG and no match
in DHK. The pilot used revision `cffead304cd07e952e0540e341ffa428f8ea957f`
and local image `sha256:db88a1f0e8fe3dc561e9ff46356a7a0dcd03068195a14d4247398b75a3668be3`,
layered on the previously verified minified image. The focused colour and
encoder specs passed 12 examples. Edge repeated both in-shop and wrong-shop
caption-free checks at 1440 px in DHK and 360 px in CTG, with zero attempted
external browser destinations. The comparison used only the existing
development photos, the restricted runtime role and the isolated encoder.
The team still needs independently captured colour lookalikes under varied
lighting and backgrounds to check generalization.

## Development matcher refinement · December 10, 2026

Compared the same 13 pilot-v2 development case rows on the same two live Fashion shops. The baseline was the app at `3e0ad7d`. The revised Rails and Sidekiq code was `925b65ae5fb618ed5307d151a798e30e47c76f27`, layered onto the previously verified minified app image. The tuned image is `sha256:0b1e75be5b91df07ff97fb23b445e8974341b09337c9e8f4dc38ab85c9691d38`. The encoder was rebuilt locally. No frontend assets or stored gallery embeddings changed.

| Development result | Live baseline | Live revision |
| --- | ---: | ---: |
| Expected positive SKU surfaced in up to three cards | 3/8 | 8/8 |
| No-match rows with any product suggestion | 1/4 | 0/4 |
| Ambiguous multi-item row with no cards | 1/1 | 1/1 |
| Median service time, including image normalization and ranking | 90 ms | 500 ms |
| p95 service time over 13 rows, nearest-rank | 239 ms | 855 ms |

The earlier standalone Python run surfaced 4/8. The table uses the equivalent live Rails, PostgreSQL and private encoder path before and after. Normalizing uploads through the live path makes the baseline a separate measurement. The five recovered positives were the folded blue tee, rolled black tee, black tee among other items, tan coat cuff, and oxblood coat collar. The ambiguous box photo now asks which item to look for.

The revised worker compares the center and up to nine overlapping crops against the existing catalogue references. Rails accepts possible matches above 0.77, or above 0.67 when one unambiguous colour in the caption agrees with the recorded primary catalogue colour. It rejects explicit colour conflicts. The reported wrong-shop case now declines the CTG oxblood coat when the caption asks for the tan coat. A separate replay with the colour cue removed still surfaced the CTG oxblood coat as a tentative suggestion. Image-only discrimination is still a release risk. No foreign SKU was returned.

Executed the development comparison through `bundle exec rails runner /tmp/development-live.rb` in the live pilot Rails container, using only development photos and the existing fictional shops. The same external scratch harness wrote `development-live-before.log` and `development-live-tuned.log` under `D:/Temp/plugent-phase2-photo`. The focused encoder and colour-hint RSpec files passed **9 examples**. Edge reran the two viewport flows using the updated matcher and existing minified assets. It passed photo cards, current-price follow-up, Staff denial, cross-shop exclusion, hidden and archived item checks, invalid bytes, encoder outage, payment and M058. The candidate final photo files and text holdout were untouched. This is tuning evidence, with no independent accuracy sign-off.

### Photos the team still needs

- Take new views of two visually similar polos or panjabis with different labels or collars, one in each shop. Supply a clean front and label/detail reference for each, then independent phone queries from another session. Include plain-image and captioned wrong-shop cases.
- Capture the tan and oxblood coats side by side under neutral lighting, individually and with a tight cuff or collar crop. Test the same photo with no colour cue and with a correct one. If the original coats are unavailable, use two verified equivalents with separate SKUs and complete reference sets.
- Add fresh folded, rolled and cluttered phone photos of the two event tees. Keep at least one scene containing a tee and another object for an item-clarification case. Add a second reference view and a separate-session query of the white printed top.
- Expand the independent final set with clean, dim, cropped and out-of-catalogue photos across the planned products. Record exact SKU evidence and image permission, and keep these captures apart from development. See the [photo evaluation plan](P2-04_PHOTO_PLAN.md).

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

## Phase 2 engineering checkpoint

- `0be5344` adds targeted text coverage for Bengali missed visits, implicit bookings, order follow-ups, combined price and stock questions, and follow-up context for two compared products. Unknown fees, arrival times and policies retain clarification or handoff. Focused Rails run recorded 22 examples with zero failures.
- `b7a2772` adds the Owner-only Test Chat usage display and separates transient buyer photo bytes and captions from the durable job queue. The production image built in 171 seconds and contains the minified Vite manifest. The browser verified both pilot shops at 1440 and 360 px, including a successful private photo match, one additional photo attempt and unchanged model spend. A separate browser pass covered compound price and stock, a Bengali missed visit, an implicit booking, Staff denial and cross-shop usage denial.
- A real Redis probe verified the five-turn-per-minute preview limit per Owner, photo quota isolation between shops, and model reservation rejection above budget. The probe saved a durable Redis backup while a fictional photo turn was pending, then cancelled the turn and restored the backup into a fresh Redis instance. The restored queue still contained the turn metadata. It could not recover the deleted original or caption. The current worker also refused an old inline photo payload.
- Deployment sign-off still needs confirmation that the temporary Redis service is excluded from platform snapshots and any older backups containing inline photo data are retired under the SRS seven-day deletion rule. Keep independent photo scoring separate and use the agreed 85% top-three recall, at most 5% false acceptance and zero cross-shop or ineligible results. Gate 1 and reserved evaluations were left untouched.

## Seven-day photo deletion and backup restore rehearsal

The December 10 local run used the minified production app image from `b7a277235c34ad5758a26035d085a54cb108c80d` with `RAILS_ENV=production`, pinned Redis 7.4.12, new empty stores on an internal Docker network, and a synthetic image and caption. The temporary service used a private memory-backed filesystem, no published ports, and no snapshot or append-only persistence. The probe exercised the app's preview store and the same one-time read the worker uses. It did not boot the full web stack or restore PostgreSQL, object storage, host snapshots, or external backups. Rails logged a nonfatal startup warning for the intentionally absent PostgreSQL server.

| Check | Observed result |
| --- | --- |
| Unsafe photo-store settings | Rails rejected an absent endpoint, a separate database on the durable Redis server, and a temporary endpoint with persistence enabled. The misconfigured store remained empty. |
| Backup while all three photo turns were pending | Redis saved a real RDB. Durable rows had an empty text field and a photo marker. They held neither the photo nor its caption. The snapshot checksum was `A4FD386B247F930D2948E07B5239F0E29B453652A49FB1BFD4F2D25031303610`. |
| Cancel and consume | Cancellation removed the first payload immediately, and the cancelled preview was unavailable. A different actor could not claim that turn. The worker-store read returned the second payload once and erased it from Redis. |
| Restore before expiry | A fresh Redis loaded the unrelated control and all three pending turn records. With a fresh temporary store, none of the restored records could recover a photo or caption. The upgraded reader refused synthetic legacy inline photo data. |
| Natural expiry and second restore | The unprocessed photo and caption expired on the normal five-minute timer. The matching turn metadata expired in both queue instances. A second fresh restore of the same RDB after expiry loaded only the unrelated control key. No clock or TTL changes were made. |

The first restore attempt exposed a Docker setup issue. The Redis container's startup script tried to change ownership of the read-only mounted RDB. The successful attempt explicitly ran the container as the image's Redis user. The archived snapshot remained read-only during restore.

[Target deployment rehearsal and sign-off checklist](P2_PHOTO_LOCAL_RUN.md)
