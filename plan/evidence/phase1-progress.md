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

## Remaining scope

Settings, knowledge, the saved setup wizard and two templates are Stage 5. Bangla CSV preview and confirmation for those templates are Stage 6. Variants, private images, additional templates, final narrow-screen and full integration checks, restore and release evidence remain outside the approved local demo. Carry remaining branding and channel setup links into their assigned cleanup rows.
