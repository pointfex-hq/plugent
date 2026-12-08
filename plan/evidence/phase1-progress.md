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
| P1-10 | Variants, item lifecycle and private media remain. |
| P1-11 | Fashion and services verified. Four templates remain. |
| P1-12 | Saved setup, settings, knowledge, stale-tab handling and owner-only access verified locally. |
| P1-13 | Import verified for two templates. The wider template matrix, full image handling and production retention remain. |
| P1-14 | Desktop setup and import verified for two shops. Full 360 px and deferred feature checks remain. |
| P1-15 | Two-shop staging acceptance, restore rehearsal and team release evidence remain. |

The local demonstrations cover the isolation part of FR-01, two templates under FR-02, the create/list part of FR-03 and FR-38, and two-template CSV under FR-04. Knowledge storage and editing cover the Phase 1 part of FR-05. Language, tone, delivery fee and instructions cover part of FR-07. Owner and Staff checks cover the implemented paths of FR-43. The PostgreSQL and request tests provide local evidence for NFR-07 and part of NFR-08. Full SRS acceptance also needs the deferred features, staging, and team evidence. [Main SRS](<../Plugent Main SRS by Team Pointfex.md>)

## Remaining scope

Finish item editing and archiving, variants, private images, four additional templates, full 360 px and integration checks, production import retention, restore and release rehearsal. Complete the cold development Compose check and carry remaining branding and channel setup links into their assigned cleanup rows. Orion deferred the independent Gate 1 check until Phase 1 is fully complete. This branch is `pramit/phase1-catalogue` and remains local.
