# Phase 1 independent design review and acceptance

> **Phase 1 review baseline.** [Current team status](../docs/team/STATUS.md#start-here) · [Remaining Phase 2 plan](phase-2-remaining.md) · [Open issues](../docs/team/OPEN_ISSUES.md)

**Requirements baseline:** [Plugent Main SRS by Team Pointfex](<Plugent Main SRS by Team Pointfex.md>). Check in-scope SRS IDs and acceptance evidence before marking a phase, MVP or handoff complete.

## Current review baseline

The team-owned image passed local browser signup and confirmation, inbox isolation, restricted runtime and disposable account cleanup. The probe verifies RLS mechanics. The independent run at `f498779` passed and Go was recorded at `cbdff1f`. Phase 1 contract reviews are tracked separately. See the [current report](gate-1/GO-NO-GO.md).

A second agent independently reviewed the initial design, relevant pinned Chatwoot CE source and the revised system design. Its review focused on failing requests and lifecycle events. The main plan was updated to cover the findings below. **Fixed in this design** means the design now states the rule and its test. It does not report an implementation fix.

## Findings reviewed and dispositions

| ID | What breaks in the earlier design | Design correction and linked ticket | Evidence required before release |
| --- | --- | --- | --- |
| DR-01 · Blocker | A tight DB role starts Rails and can sign into seeded Account but native creation/deletion may fail because per-Account conversation and campaign sequences are created/dropped through native DB triggers. | Preserve native sequence functionality without making runtime own new tenant tables or allowing RLS bypass. Exercise the exact deployed role on a fresh disposable Account. P1-03/P1-06. | Browser signup/email confirm → new Account → Inbox test conversation → permitted native deletion. Repeat migrated account scenario and inspect the live runtime role. |
| DR-02 · Blocker | Scoped Rails calls still make no proof of Word's JWT/RLS rule. Privileged pool connection or leaked tenant context would make isolation unprovable. | Non-owner non-bypass role, forced RLS, reads plus write checks, verified context on same transaction/connection, absent context denies, signed architecture deviation or revised auth design. P1-03/P1-06. | DB tests with final app role for A, B, missing, rollback then pool reuse, nested context switch and workers. Record §7.4 disposition. |
| DR-03 · Blocker | Native account controller accepts multiple actor types; account access does not grant write access. A revoked user or last-admin edit makes assumptions false. | Human dashboard identity only, action policy, verified scoped parents/children, role mapped to current Administrator. Serialize the security-sensitive membership/write boundary and protect last admin across supported changes. P1-03/P1-06/P1-07. | Anonymous, wrong account, bot/integration credential, Staff write, multi-account different roles, suspended/revoked account, demote/delete last admin, competing admin changes. |
| DR-04 · Blocker | Generic blob URLs or cached bytes can outlive account context. A normal image element may not carry native API auth headers. | Private object service, authenticated account-scoped reads/no-store, authorized fetch and revocable local URL in Vue. Restrict pending/finalize/purge transitions. Keep native Inbox media working. P1-10/P1-14. | Cross-account and copied URLs denied, auth happens before conditional/cached reads, wrong parent denied, malformed file fails, no stale Account A image paints after switch, failed finalize/orphan cleanup, archived item media inaccessible. |
| DR-05 · Blocker | Two CSV confirms, a later manual create, or lost reply can leave partial/duplicate products if only app validation checks SKU. | Lock immutable preview, account-normalized SKU constraint, explicit valid row set, atomic writes with stored result, and expiry/tombstone rules. Changed schema or colliding SKU needs fresh preview. P1-13. | Real Rails/Postgres independent connections, competing same-preview confirms and overlapping previews/manual create. Rollback late conflict, lost response/replay, malformed replay, revoked role and expired preview. |
| DR-06 · High | Native onboarding changes its own state, and old Vue tabs can overwrite step completion or render previous-account data. | Own unique Plugent profile row and server revision, handle existing Account initialization, prevent stale writes/response rendering. P1-06/P1-12/P1-14. | Native onboarding stays functional, create/reload existing Account, stale tab sees 409, discard late response on account switch, wizard resumes after refresh, authenticated SMTP flow works. |
| DR-07 · Blocker | Native scheduled/admin deletion can remove or soft-delete users before cleanup. FK-only protection can break core deletion; cascade-only can abandon private media. | A/B freeze shared removal adapter with durable purge records, or gate both removal paths for Plugent Accounts before side effects. Prove dispose of a scratch native Account regardless. P1-03/P1-10/P1-15. | Scheduled and admin route lifecycle, pending and final objects, suspended Account behavior, restore linkage; if gated verify no mutation and documented admin recovery. |
| DR-08 · High | Hub is contacted in production job paths that development-only smoke misses. Optional startup/signup features can mutate data or need egress. | Team-owned image, production-like scheduling with Hub blocked, app readiness and mail checked. Disable/contain unnecessary upstream enrichment. P1-02/P1-15; CE-03. | Record cold boot, signup, second tenant, worker cycle, catalogue and manual Inbox under production-like egress. Check no owner business name unexpectedly changes. |
| DR-09 · High | Four people cannot allocate a fifth QA owner. C receives too many cross-component dependencies and a calendar target might replace evidence. | A takes fixtures/release, B owns storage internals, C owns DB consumers and testable API slices, D owns browsers and mocks. One lead per ticket and handoff criteria. P1-04/P1-09/P1-15. | Dependency graph check and dated four-owner board. Verify mocks ↔ real contract, throughput through the first slice and re-estimate remaining work. |

Source references reviewed: [Account lifecycle and DB triggers](https://github.com/chatwoot/chatwoot/blob/v4.20.3/app/models/account.rb), [native signup builder](https://github.com/chatwoot/chatwoot/blob/v4.20.3/app/builders/account_builder.rb), [Agents controller](https://github.com/chatwoot/chatwoot/blob/v4.20.3/app/controllers/api/v1/accounts/agents_controller.rb), [native attachment URLs](https://github.com/chatwoot/chatwoot/blob/v4.20.3/app/models/attachment.rb), [Hub version job](https://github.com/chatwoot/chatwoot/blob/v4.20.3/app/jobs/internal/check_new_versions_job.rb).

## Design experiments already run

The reviewer exercised a small serialized, in-memory SQLite model of the proposed CSV write-and-receipt transaction. All five expectations held.

1. Lost response after commit returned the same receipt on retry.
2. Submitting the same preview with a changed fingerprint was denied.
3. A conflict on a later SKU rolled back earlier batch inserts and the receipt.
4. The same SKU was allowed in two different accounts.
5. An interrupted transaction before its receipt left no rows or result.

This model validates the transaction shape under serialized execution. It cannot establish concurrency or Rails behavior.

A separate disposable, in-memory [PGlite](https://pglite.dev/docs/) PostgreSQL 19 design probe passed six scenarios. A restricted role could not create a sequence in a schema without compatible privileges. On one connection A and B were isolated and missing context denied reads after commit and rollback. Staff could read but not write, an Owner could not insert into another account, a composite foreign key blocked a cross-account media link, and a cleanup claim blocked a late media finalize in the modeled order. This is a schema and protocol prototype. It does not prove the Chatwoot triggers, production PostgreSQL version, real Rails pool, real concurrent requests or object-store races.

The roadmap dependency check found 15 tickets plus Gate 1, no missing ticket references, and no cycle. It verified the migration → API → UI → first-slice demo → release order.

## Execution-time verification

| Stage | Owner | Test evidence |
| --- | --- | --- |
| Gate 1 | A/B | Pinned CE source and deploy configuration, login/signup/reset, PostgreSQL role/lifecycle probe with disposable fixtures, production-like Hub policy, full migration order and dependency checklist. |
| DB and storage | B | Actual PostgreSQL with runtime role, RLS reads/writes and transaction-pool reuse, parent/child tenancy constraints, revocation order, runtime vs migration credential separation, media claim/commit/purge and restore link. |
| API and domain | C | Rails request/service specs for per-role views/writes, currency precision, revision rejection, account switching and CSV confirmation. Test late statement failure and concurrency with more than one DB connection. |
| Vue and E2E | D | Component schema contract, Playwright real server at desktop and 360 px, stale responses, media fetch lifecycle, progress save/resume, six templates and UTF-8 BOM export. A checks real Windows Excel open/edit/import and replay evidence. |
| Release | A, B/C/D sign their checks | Authenticated two-business live demo. CE build without paid paths, outage + recovery, DB/blob restore including nonempty catalogue, safe rollback rehearsal, exact SHA/image/migration versions, evidence link and unresolved issues. |

**First failure to resolve at Gate 1:** confirm the native Chatwoot lifecycle works with restricted runtime credentials and get the written Word §7.4 authentication disposition. If either fails, the release remains held. [System design](10-phase-1-system-design.md) · [Roadmap](01-foundation.md)
