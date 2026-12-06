# Gate 1 Go / No-Go report

**2026-12-07 (Asia/Dhaka). Single-host live checks: GO. Full Gate 1: No-Go. The second member supplied a second CE image build, but the latest log still stops before Compose startup. Replica runtime checks and named contract approvals remain unverified.** The two Owner signup, email confirmation, Inbox and restricted-role checks passed. The live password reset and disposable Account deletion have now passed as well.

## Live sandbox evidence

| Check | Result | Evidence |
| --- | --- | --- |
| CE sandbox startup | **Pass on this host** | Chatwoot `/health` HTTP 200 and `{"status":"woot"}`. The Super Admin UI reported `v4.20.3`. Mailpit was reachable and captured two test messages. [Compose image pins](compose.yaml) identify the expected digests; direct Docker socket inspection remains unavailable in the agent session. |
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

## Second-member source rerun

| Check | Result | Evidence |
| --- | --- | --- |
| Pinned source commit | **Match** | The submitted build reported `bd8fd880b44165deb1e44b1e832764747929e88b`. It matches the GitHub commit for the Chatwoot `v4.20.3` tag. |
| Built CE image | **Reported built** | Latest reported local image ID: `sha256:7783e65ced4c2853a7e7adf67a311d78f994b83064799d0c16a6bf8a7ec2083a`. This is a log-reported image ID. The earlier report listed `sha256:f2b5d4edd6d9984e7aa534dd9118d32d82a7ab67be1b2234e7fbca89ccc55704`. The source SHA matches the pinned release in both logs. The Docker socket remains unavailable for independent image inspection. The ten Dockerfile warnings concern instruction casing and legacy ENV syntax. |
| Compose startup on the replica | **Failed in submitted run** | Both runs failed before startup because `GATE1_SOURCE_IMAGE` was missing for `migrate`, `rails` and `sidekiq`. The latest transcript shows a Docker build/export, which the fixed `--reuse-image` path skips. The repository copy on `dev` at `68989b4` passes the image and ports in an explicit Compose env file. The planning workspace has a separate older script. Use the updated `dev` checkout below. |
| Replica HTTP health | **Unverified** | Direct request to `http://localhost:3310/health` returned connection refused, and Mailpit on port 3812 was also unreachable. The original sandbox still returned HTTP 200 on port 3300. |
| Replica runtime role and Inbox smoke | **Unverified** | No replica DB role or Inbox result followed the Compose errors. The restricted role and Inbox isolation on the original host remain passed. |
| A/B/C/D contract sign-off | **Unverified** | The latest submission asks to reconcile sign-off, but its attached text is a build log without approvals. The [sign-off record](API-DB-SIGNOFF.md) has no names, dates or approvals for A/B/C/D. |

## Close the gate

On the second member's host, first update the checkout of the repository's `dev` branch, then resume with the already-built image:

```bash
git switch dev
git pull --ff-only origin dev
grep -n 'runtime.env' plan/gate-1/reproduce-source.sh
bash plan/gate-1/reproduce-source.sh --reuse-image
```

The grep must show the explicit runtime env file before running the script. This mode rechecks the CE build commit and image ID before starting the isolated stack. Record HTTP 200, the restricted web/worker database role, and an own-account Inbox operation plus denied cross-account access. Attach the named A/B/C/D approvals to the contract before changing the full verdict.

[Compose and test runbook](README.md) · [API/DB contract](API-DB-SIGNOFF.md)
