# Gate 1 Go / No-Go report

**Requirements baseline:** [Plugent Main SRS by Team Pointfex](<../Plugent Main SRS by Team Pointfex.md>). Check in-scope SRS IDs and acceptance evidence before marking a phase, MVP or handoff complete.

## Decision · 10 December 2026, Asia/Dhaka

**Gate 1 Go.** The independent second-PC test required by the [Gate 1 guide](README.md#walkthrough-and-evidence) passed.

- **Evidence** — `Plugent-PC-test-2026-12-10.md`, “Independent Gate 1,” submitted by a Pointfex teammate. The report identifies the PC and date. The runner's name was not included.
- **Build** — Linux Mint 22.3 x86-64, clean checkout at `f498779a8875ef313f4e00194b41b5f83b067090`, fresh Compose volumes, and a cold production build. The embedded revision matched. Image ID `sha256:70aa1fa059def617b489c7601b673db3f1fb8fdbc7bc24ff52464856526c7021`.
- **Application** — Health returned 200. Chrome verified branded admin onboarding and both Owner dashboards. The synthetic Owners confirmed through Mailpit. All eight own-shop reads returned 200 and all eight opposite-shop reads returned 401. A scratch password reset invalidated the old password and session and rejected token reuse. Signup was restored to disabled.
- **Database and worker** — Rails and Sidekiq used `gate1_runtime`. Transactional row-security checks passed for absent, own and opposite tenant contexts, including denied foreign writes. The worker deleted a disposable account and both of its display sequences.
- **Traffic** — The disposable browser blocked the deliberate isolation canary. The successful walkthrough recorded no external browser requests or external hosts in the captured application guard logs. The test used internal service networks and loopback access. Monitoring covered the documented test surfaces.

Phase 1 contract reviews remain in the [sign-off record](API-DB-SIGNOFF.md). The teammate's Phase 2 text and Gemini results are outside the Gate 1 decision.

## Local rehearsal · 7 December 2026, Asia/Dhaka

The local technical rehearsal passed on a working tree based on `0fe17c1`, with fresh PostgreSQL and storage volumes in `plugent-final-gate1` and image `sha256:b5c54c2b729c827f9a5b29dfb195526a424fc3ce52ba5afcb299580aad8c2be7`.

| Check | Observed result |
| --- | --- |
| Build and startup | Production image built on D:, with asset compilation on a network-disabled build step. PostgreSQL, Redis, Mailpit, Rails and Sidekiq started. Loopback `/health` returned 200. An AI SDK warning appeared before the installation config table existed, and migration completed. |
| Real browser | Edge showed Plugent onboarding and submitted the admin form. Browser signup and confirmation returned 200, the message arrived in Mailpit, and the authenticated dashboard opened. Browser interception blocked external requests by policy and recorded zero attempted external hosts in the final walkthrough. |
| Accounts and sessions | Two synthetic owners confirmed email, signed in, created and read their own inboxes and conversations. Six foreign-account requests returned 401. Both resets invalidated old passwords and sessions and rejected reset replay with 422. Signup restored to false. |
| Database and worker | Rails and Sidekiq sessions used `gate1_runtime`. The disposable RLS probe passed missing context, tenant A/B read scope, foreign insert denial and schema CREATE denial. Sidekiq removed a disposable Account and both display sequences. This probe covers policy mechanics. Catalogue RLS still needs Phase 1 implementation and tests. |
| Isolation and branding fixes | The internal network kept the app and its dependencies isolated. A fixed-target relay exposed only Rails and Mailpit on host loopback. The test-only browser CSP was adjusted for the dashboard's script runtime. Signup heading, logos and installation title use Plugent. Known Hub registration, version, relay and support paths were removed or replaced with local behavior. |
| Rebuild | Locked Ruby and pnpm dependency layers were reused on source rebuild. Changing only the revision took 1.83 seconds and reused compiled assets too. Gate 1 starts Rails from baked gems. |

## Historical upstream reference evidence

The report below describes the earlier upstream release and replica. Keep it as reference evidence for those images.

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

## Historical closure criteria (superseded)

Record the independent runner's name, date and confirmation of their successful live run. The submitted transcript ends before Compose startup, and Codex performed the successful follow-up above. Record the four named approvals and A/B's acceptance of the Word §7.4 adaptation in the [API/DB sign-off record](API-DB-SIGNOFF.md) before changing the verdict.

[Compose and test runbook](README.md) · [API/DB contract](API-DB-SIGNOFF.md)
