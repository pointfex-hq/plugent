# Orion's local Phase 1 product slice

The local implementation branch starts at review snapshot `b5adc84`. Orion authorized local work ahead of the independent Gate 1 run and acceptance into `dev`. Reconcile this branch with the accepted team baseline and rerun the affected checks before any team integration. The team retains ownership of the recorded Gate 1 and contract decisions.

| Stage | Local implementation | Evidence |
| --- | --- | --- |
| 1 · C01–C04 | `53a03ea` | Test Compose base build succeeded and reported the supplied revision stamp. The isolated source image passed health, native browser signup, confirmation and dashboard, two password resets, six cross-account inbox/conversation denials and test mail delivery. Browser interception recorded zero external hosts. Worker logs showed no errors from the disabled hosted lookups during the exercised flows. Internal Docker networking prevented external access. The image reported CE, had no enterprise directory and contained the license. |
| 2 · P1-06 | `298bfec` | Ran `db:chatwoot_prepare` on the existing sandbox and in a new database. PostgreSQL reported forced row-level security and two catalogue policies after fresh setup. A disposable runtime-role probe passed own and missing-context reads, foreign read and write denial, and context reset on rollback. |
| 3 · P1-07 | `ffc40f3` | Used the real login and catalogue endpoints in the separate Phase 1 project. Owner create and list, Staff list, foreign and outsider denial, duplicate SKU, same SKU in a different shop, exact zero BDT, quoted service, invalid precision and stock, invalid cursor and submitted account-ID rejection passed. |
| 4 · P1-08/09 | `ab104dc` | Vitest passed two catalogue component cases covering decimal text on save and discarding a late response after switching shops. Real Edge browser walkthrough passed on code revision `d133fdf`. The Owner opened Catalogue from the sidebar, saved a product at BDT 650.00, saw it after refresh, and switched to Bangla. The second shop saw its own records. Staff could read the first shop’s product and had no save action. The browser attempted zero external hosts. |

## Reproduce the local setup

Set `PLUGENT_REVISION` to the checkout SHA in the calling shell before building the shared Dockerfile through either inherited Compose file. In PowerShell, use `$env:PLUGENT_REVISION = git rev-parse HEAD` from the repository root. Use the [isolated setup guide](../gate-1/README.md) with a new project and ports. Put `phase1-local.override.yaml` last in the Compose overrides. Use a separate Redis database index when loading a second test database, since the native seed writes an onboarding flag. After native migration and the restricted runtime setup, apply `phase1-runtime.sql` as the sandbox migration user before starting Rails or Sidekiq. This supplies the narrow catalogue grants to the non-owner runtime role.

The versioned PostgreSQL setup is shared by migration and Rails schema loading so the catalogue retains its policies on a fresh database. The prototype protects accounts with catalogue data from both scheduled and admin-driven removal. Continue using the documented removal path for a disposable empty account.

## Final local checks

- Code revision `d133fdf5fbeef2d925b49c11739ad2842f6e22fa` passed the combined catalogue API and browser checks. The demo image uses the tested browser bundle and the tracked schema file. Rails and Sidekiq start from that same image and the health endpoint returned 200 after restart.
- A probe through the actual runtime role passed Staff write denial inside the database, own and foreign visibility, and transaction context reset after commit, rollback and connection reuse. An existing session lost permission after suspension and membership revocation. The scheduled deletion service and worker preserved the protected shop. Sidekiq removed an empty disposable account and both native sequences.
- Focused RSpec passed three Hub and version-job examples in a separate test database. Vitest passed two catalogue examples. RuboCop passed for the changed Ruby paths using Git line endings. Both Compose base configurations resolved the same supplied Git revision. The test Compose base build and isolated release-style build completed. The cold development build was interrupted when Docker's Linux engine stopped responding during concurrent builds, so the complete development build remains unverified. A serial retry of the demo build succeeded. Docker Desktop was recovered with its existing images and volumes.
- Open [local sign-in](http://localhost:3336/app/login). Use the synthetic Owner and Staff credentials prepared privately for the demo. The browser demo created sample rows in both shops and left the sandbox available for review.

## Stages 5 and 6

- Stage 5 code starts at `1e7ff01`. In Edge, both owners chose their template, resumed the wizard after refresh, saved the BDT delivery fee and Bangla instructions, and reached step four. An older tab received HTTP 409 and displayed the reload message. Both owners added, edited and deactivated a Bangla knowledge entry. API checks denied Staff access and a shop's access to another shop's private records.
- Stage 6 code starts at `a0595ee`. The browser downloaded versioned UTF-8 BOM files for fashion and services. Both Bangla uploads showed their valid rows before confirmation. Reload recovered the preview. Confirmation saved one item, and a second reload recovered the receipt. The clothing preview also flagged an invalid row. No external browser requests were observed.
- API and PostgreSQL checks covered Bangla digits, exact BDT and stock, a multiline service with a quotation, missing and unsupported image references, duplicate SKUs, malformed headers, upload limits, and unconfirmed previews. Two separate PostgreSQL connections waited on the same account lock and returned the same receipt for one batch. A competing manual entry and CSV confirmation produced one item for the contested SKU. A late conflict rolled back the entire failed batch.
- Another owner in the same shop could not recover an import they did not start. An expired preview returned 410. A committed receipt could be replayed after the preview expired, then returned 410 after its seven-day retry window. A later preview trimmed private row data from expired previews while keeping their IDs. A periodic retention job remains release work.
- The migration upgrade and a fresh schema load both passed. The fresh database had row-level security enabled and forced on all five Plugent tables. Only the isolated test database needed an empty migration marker corrected after the Rails generator's blank Stage 6 file was accidentally included in the Stage 5 rehearsal copy. The blank migration was kept out of the Stage 5 commit.
- The running application code is `a939cffba8d58e7edf6f00c12b269837ecb13f0f`. The last image layer corrected the English locale file and retained the tested browser bundle. Rails and Sidekiq share image `sha256:9fb96358fdf8b22a728cc941646513f92afbdc9cf27a38c3a9131ce05addd884`. The sandbox remains on loopback with application egress isolated. Rails filtered the knowledge body, instructions and upload fields in request logs.
- RuboCop passed for the Plugent Ruby paths. Frontend lint reported zero errors, with warnings for template formatting and dynamic translation keys. The focused catalogue component tests passed after updating their router stub for the import link. The three Hub and version-job RSpec examples passed again against the combined checkout.

## Demo on this PC

Use [local sign-in](http://localhost:3336/app/login) and the private synthetic account details already prepared on D:. Owner A is the clothing shop and Owner B is the service shop.

1. Open **Business setup**. Use **Previous step** to review the saved template, delivery fee or knowledge entry. Refresh and verify the step and saved text are still there.
2. Open **Catalogue**, then **Import catalogue CSV**. Download the selected shop's template. Upload a Bangla CSV with a fresh SKU, preview it and confirm the accepted rows.
3. Refresh the receipt page and open the catalogue. Check that each accepted item appears once. Staff can view the catalogue for their own shop and has no access to setup, knowledge or the import screen.

## Ticket status

| Ticket | Status for the local slice |
| --- | --- |
| P1-01 | Prior source and license baseline recorded. |
| P1-02 | Local build and startup verified. Independent Gate 1 deferred by Orion. |
| P1-03 | Native account, restricted role and worker checks verified locally. Team sign-off remains. |
| P1-04 | Local implementation follows the proposed first-slice contract. Named track approvals remain. |
| P1-05 | Meta preparation and live provider work remain team tasks. |
| P1-06 | Catalogue and setup storage and isolation verified in the local database. |
| P1-07 | Scoped catalogue create and list verified. |
| P1-08 | Catalogue screen verified with the real API. |
| P1-09 | First browser product demo verified and approved by Orion. |
| P1-10 | Catalogue details, variants, visibility, archive and private images verified locally. Storage choice awaits review. |
| P1-11 | Six templates and all six generated CSV formats verified. Fashion and services completed the full browser setup. |
| P1-12 | Saved setup, settings, knowledge, stale-tab handling and owner-only access verified locally. |
| P1-13 | Six-template import, simultaneous confirms, Excel round trip and background retention verified locally. |
| P1-14 | Edge verified the full desktop and 360 px flow across two shops. Additional SRS browser/device coverage remains for release. |
| P1-15 | Fresh local install, two-shop rehearsal and separate recovery passed. Team staging, compatibility sign-off and release acceptance remain. |

Local evidence maps to account isolation (FR-01 and NFR-07), templates (FR-02), catalogue and images (FR-03 and FR-38), CSV (FR-04), stored knowledge (Phase 1 of FR-05), language, tone, delivery fee and instructions (Phase 1 of FR-07), and Owner/Staff permissions (FR-43). The restricted database and private routes cover part of NFR-08. The 360 px Edge run and local restore support parts of NFR-12 and NFR-15. The later-phase assistant and order behavior and full staged SRS acceptance still need their own tests. [Main SRS](<../Plugent Main SRS by Team Pointfex.md>)

## Local Phase 1 completion work

The catalogue now has item editing, visibility, archiving, variants and authenticated image upload and removal. Archived items stay off the active list, their image bytes are removed and their SKU stays reserved. The six setup templates offer starting fields, default tone, workflow guidance and sample replies. All six generated files passed a real Rails/PostgreSQL API import with Bangla text and digits. The catalogue, details, setup and import screens share the English/Bangla selector on Catalogue.

A source build using the production Dockerfile passed, stamped its source commit, reported Community Edition, excluded the enterprise directory and included the original license. A fresh PostgreSQL install showed forced row-level security on all seven Plugent tables. The restricted role had no bypass or role-creation privilege. For the local signup rehearsal, enable account signup in Installation Config after the schema load. The installer seeds the native setting to false, which can take precedence over the environment variable. Two synthetic owners confirmed their accounts through local mail, created inboxes and conversations, reset passwords and were refused access to the other shop's native records.

The real API passed stale product and variant updates, image type and size validation, private reads and foreign and anonymous denial, removal, archiving and reserved SKU behavior. A real Sidekiq worker trimmed an expired CSV payload, kept the tombstone, removed a very old preview and preserved a current one. Two concurrent confirmations through separate PostgreSQL connections returned one receipt. When a manual save competed with an import for the same SKU, one write won and the losing import left no partial rows. RuboCop found no offenses in 30 Plugent Ruby files. The frontend formatter, lint and two Vue component checks passed. The three focused Hub and version-job RSpec cases passed. These are local tests with synthetic data.

Edge completed the fashion shop at desktop width and the service business at 360 px, with saved setup, stale-tab rejection, Bangla knowledge, CSV preview and confirmation, and receipt recovery after refresh. The Owner saved a variant and private image, changed visibility, switched the screen to Bangla and archived a separate item through the UI. Staff could read permitted catalogue images and had no edit actions. The browser recorded zero attempted external hosts. Application containers used an internal-only network. Windows Excel opened the downloaded CSV, edited a Bangla product and saved a UTF-8 CSV that imported with the original name, colour, price and stock.

The normal test Compose image also built successfully and reported the supplied source SHA. The final production-style image was built from `6555a8c13944299f07f95d044c052f5393c66733`, with image ID `sha256:1094e784349e5afc5da257a764c8527cc843638579a7eec4de11004ae991143d` and migration `20261208194726`. In a separate local project, recovery took 19 seconds to a native attachment read. The restored app also served the expected private image bytes to its Owner and denied foreign and anonymous requests. On the recovered copy, the older Stage 6 image passed health and a database read before the current image was restarted. The rehearsal changed neither the live application database schema nor its deployment. Small synthetic data on a local disk gives no production recovery time or backup frequency guarantee.

During feature development, the cold development build was stopped while compiling native gRPC after the machine ran low on memory. The production rebuild passed after Docker Desktop recovered and the two local application stacks were stopped for the build. The follow-up results are recorded below.

### Rehearse a local restore

1. Use a separate Compose project, loopback ports, database and Redis namespace. Start PostgreSQL, Redis and the local mailbox. Prepare a fresh database with the tested CE image and verify the migration version and runtime grants.
2. Pause writes in the synthetic source environment. Capture a PostgreSQL custom-format dump and a separate archive of `/app/storage` for native attachments. Keep both artifacts outside Git. Resume source services.
3. Restore the dump into a new empty database with the appropriate migration owner and runtime role already present. Restore native attachments to the rehearsal volume. The SQL dump also contains the private Plugent catalogue images.
4. Boot Rails and Sidekiq against the recovered database and isolated queue. Sign in as the Owner, open a restored product, compare image bytes, and verify an anonymous session and an Owner of another shop cannot load it. Read a restored native attachment, record elapsed time and keep the source database available.

### Full test run on December 9, 2026

| Suite | Result |
| --- | --- |
| Community Edition Rails, all 718 spec files across two isolated PostgreSQL and Redis test databases | 8,562 examples, zero failures, two pending because the Enterprise audit module is absent |
| Vue and JavaScript with coverage | 5,569 tests passed across 589 files |
| Repository Playwright suite against a fresh local instance in Edge | Five passed, including sign-in, invalid password, agent onboarding and API inbox creation |

The first runs exposed stale signup, version-job, email, and support-link tests. The updated tests verify Plugent's local behavior. The stylesheet config already used `postcss-import` through another package. Declaring the same locked version directly fixed 64 frontend files that failed to load in a clean test install. The Rails tests for website branding now stub both DNS checks and HTTP responses. The installer tests ran with Bash in the test container. The Rails and browser test applications could reach only their isolated dependencies. The browser was configured to block external traffic.

### Development build

A clean Compose base build completed with no layer cache on source revision `55e6296`. The Rails and Vite development images then built from the local Plugent base on `0b22ace`, reusing the compiled gems. After the Compose-only Vite settings fix, isolated smoke checks passed for Rails health, the Vite client served to another container, and the Sidekiq worker heartbeat. The Windows checkout retains Unix line endings for Docker entrypoints.

### Team release evidence

The local candidate keeps bounded image bytes in PostgreSQL. A and B review that storage decision, backup retention and staging capacity. A chooses and verifies HTTPS staging, owns the release decision and records approvals. B verifies the restricted role and recovery in staging. C signs off role, catalogue and import behavior. D signs off the browser matrix. Staged rollback, production-scale recovery targets and additional browsers/devices remain open. Screenshots or test results from Orion's PC cannot provide independent evidence. Orion asked to defer the independent Gate 1 check until Phase 1 is fully complete. This branch is `pramit/phase1-catalogue` and remains local.

## Team handoff

Start with [team status](../../docs/team/STATUS.md). It links current Phase 2 evidence, run instructions, decisions and track ownership.
