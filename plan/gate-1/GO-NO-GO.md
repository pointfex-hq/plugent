# Gate 1 Go / No-Go report

**2026-12-07 (Asia/Dhaka). Technical checks passed on the original sandbox and the source-built replica. Full Gate 1 remains No-Go pending the named A/B/C/D approvals and confirmation of the independent rerun.** The replica startup error is resolved. Codex ran the follow-up on the current Docker host using the image from the submitted build log.

## Live sandbox evidence

| Check | Result | Evidence |
| --- | --- | --- |
| CE sandbox startup | **Pass** | Chatwoot `/health` HTTP 200 and `{"status":"woot"}`. The Super Admin UI reported `v4.20.3`. Mailpit captured both confirmation messages. [Compose image pins](compose.yaml). |
| Owner A registration, confirmation and login | **Pass** | Native `POST /api/v1/accounts` returned 200 without issuing an access token. Sign-in before confirmation returned 401. Mailpit delivered the confirmation, native `POST /auth/confirmation` returned 200, then fresh sign-in returned 200. PostgreSQL recorded confirmed Administrator user `2` in Account `2`. |
| Owner B registration, confirmation and login | **Pass** | Repeated independently. Signup 200, sign-in before confirmation 401, separate email delivered, confirmation 200 and fresh sign-in 200. PostgreSQL recorded confirmed Administrator user `3` in Account `3`. |
| Own-account Inbox and conversation | **Pass in both accounts** | Each Owner created an API Inbox, synthetic contact and private test conversation, six writes with HTTP 200. Each could list and show their own Inboxes and conversations, eight reads with HTTP 200. Account 2 used Inbox 1 and Account 3 Inbox 2. Both conversation display IDs were 1 and remained scoped to their Accounts. |
| Cross-account Inbox and conversation | **Pass in both directions** | Cross-account Inbox list/detail and conversation list/detail returned HTTP 401 for A → B and B → A. **8/8 cross-account reads denied**, with own-account controls returning 200. |
| Actual restricted role | **Pass** | Live PostgreSQL 16.16. `pg_stat_activity` showed Rails and Sidekiq using `gate1_runtime`. Superuser, BYPASSRLS, CREATE DATABASE and CREATE ROLE were false. Native `accounts` table is owned by `gate1_migrator`. All four Inbox/campaign sequences created by the two actual accounts are owned by the runtime role, and both conversation sequences were used. |
| Live PostgreSQL RLS prototype | **Pass** | Temporary `FORCE ROW LEVEL SECURITY` table in `gate1_probe`, bound to actual Account and Owner memberships. Own rows visible; foreign context denied; cross-account insert, update, delete and reassignment denied in both directions; no tenant context after commit and rollback; runtime CREATE in the probe schema denied. Probe table dropped. The deployed native Inbox uses Rails authorization. Catalogue RLS is a prototype, not a deployed Plugent feature. |
| Live password reset | **Pass** | A separate scratch Owner first signed in with its original password. Native reset request returned 200 and Mailpit delivered the reset email. Reset submission returned 200; old password and old authenticated session both returned 401; the new password signed in with 200; reuse of the consumed reset link returned 422. |
| Live disposable Account deletion | **Pass** | Verified Account `4` was the explicitly created `Gate 1 Disposable` fixture with zero Inboxes and conversations. Used the native Super Admin delete action. The account was absent from the UI and PostgreSQL afterward; its AccountUser membership and both `conv_dpid_seq_4` and `camp_dpid_seq_4` were gone. Accounts `2` and `3` still had one Inbox and one conversation each. |

The dashboard's native signup HTTP path and actual worker-delivered confirmation mail were used. The browser signup form was inspected; its submit button was not used because it carries a Terms and Conditions notice. No credentials or confirmation links appear in this report.

## Configuration and scope

Compose specifies signup enabled via environment, but the running release used its persisted installation setting, which was initially false. The supported Super Admin setting was enabled temporarily for the loopback-only sandbox. It was restored to false and verified in both the admin screen and live login configuration. The two test Owner accounts and their synthetic Inbox fixtures remain available for inspection. Signup was temporarily enabled a second time for the scratch user, then restored to false and checked again in live login configuration.

The requester selected Docker Compose, native Chatwoot login, Rails membership checks and PostgreSQL RLS for new tenant tables. Native identity changes the Word plan §7.4's exact JWT provision. The sandbox runtime grant permits native display-sequence creation and does not grant ownership or CREATE in the separate Plugent probe schema.

## Source-built replica

| Check | Result | Evidence |
| --- | --- | --- |
| Source and image identity | **Pass** | Docker verified the `linux/amd64` image ID `sha256:7783e65ced4c2853a7e7adf67a311d78f994b83064799d0c16a6bf8a7ec2083a`, matching the submitted build. The image reported `CW_EDITION=ce` and commit `bd8fd880b44165deb1e44b1e832764747929e88b` and had no `/app/enterprise` directory. Docker showed the same image ID for Rails and Sidekiq. |
| Compose startup and health | **Pass** | The earlier runs stopped when `GATE1_SOURCE_IMAGE` was missing. The corrected runner reads the image and replica ports from an explicit Compose env file. `--reuse-image` passed from the `dev` checkout and the synchronized local planning copy. Migration and role setup completed, and `127.0.0.1:3310/health` returned HTTP 200 with `{"status":"woot"}`. The original sandbox returned HTTP 200 on port 3300. |
| Restricted DB role | **Pass** | PostgreSQL 16.16 `pg_stat_activity` matched both container IPs to `gate1_runtime` sessions. The role had LOGIN with no superuser, role creation, DB creation, replication, inheritance or RLS bypass. `gate1_migrator` owned `public.accounts` and the probe schema. Runtime owned both conversation and campaign sequences for each smoke account. An authenticated runtime session attempting to create a table in `gate1_probe` received SQLSTATE `42501`. |
| Signup and worker mail | **Pass** | Two synthetic Owners each got HTTP 200 on native signup, HTTP 401 on pre-confirmation sign-in, a confirmation email in replica Mailpit, and HTTP 200 on confirmation and fresh sign-in. The test temporarily enabled signup in Super Admin and verified it was restored to `false`. |
| Inbox smoke and account isolation | **Pass** | Accounts `2` and `3` created Inbox `1` and `2`, respectively, plus one contact and one private test conversation each. All six writes and eight own-account Inbox and conversation list/detail reads returned HTTP 200. All eight cross-account reads returned HTTP 401 across both directions. Each account used conversation display ID `1`. |
| Hub unavailable | **Pass for the baseline** | With `hub.2.chatwoot.com:443` confirmed unreachable from Rails and Sidekiq, both services started and Rails health passed. The production-mode version check handled the refused connection. Two fresh Owners in Accounts `4` and `5` completed signup, Mailpit confirmation and login, then repeated the Inbox smoke with the same HTTP results. The temporary host override was removed after the test. |

The submitted Dockerfile build emitted ten instruction-format warnings. On an empty database the pinned image logged an AI Agents SDK initializer error about the `installation_configs` table before schema load. Migration completed and the repeat run and live web and worker checks passed.

## Close the gate

Record the independent runner's name, date and confirmation of their successful live run. The submitted transcript ends before Compose startup, and Codex performed the successful follow-up above. Record the four named approvals and A/B's acceptance of the Word §7.4 adaptation in the [API/DB sign-off record](API-DB-SIGNOFF.md) before changing the verdict.

[Compose and test runbook](README.md) · [API/DB contract](API-DB-SIGNOFF.md)
