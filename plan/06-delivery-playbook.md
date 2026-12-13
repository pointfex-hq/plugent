# Team Delivery Playbook

> **Delivery conventions.** [Current team status](../docs/team/STATUS.md#start-here) · [Remaining Phase 2 plan](phase-2-remaining.md) · [Open issues](../docs/team/OPEN_ISSUES.md)

**Requirements baseline:** [Plugent Main SRS by Team Pointfex](<Plugent Main SRS by Team Pointfex.md>). Check in-scope SRS IDs and acceptance evidence before marking a phase, MVP or handoff complete.

## Current review baseline

Start with the [four-phase roadmap](README.md), [Phase 1 assignments](01-foundation.md) and [independent Gate 1 setup](gate-1/README.md). Review the named personal branch before merging to dev.

## প্রথম কাজগুলো board-এ খুলুন

| Ticket | দায়িত্ব | Done evidence |
| --- | --- | --- |
| P1-01 Stable release ও team repo | A, B reviews | Tag/SHA, CE source/deployment choice, `upstream` ও `origin`, protected branch |
| P1-02 Unmodified boot | A + B, D witnesses | Local setup commands, health, database, worker ও অন্য laptop-এ একই run |
| P1-03 Account ও roles | B + C, A witnesses | Native account/user/role ও sample inbox flow, cross-account case |
| P1-04 Audit ও shared contract | A owns, all review | Reuse/extend/build/license decisions, permission matrix, mock payloads, API/schema freeze |
| P1-05 Meta admin prep | A | App/portfolio status, access checklist, owner ও next date |
| P1-06–09 প্রথম catalogue flow | B/C/D, A integrates and verifies | Owner first product save/list এবং দ্বিতীয় account read/write denied |

## Parallel কাজের নিয়ম

প্রতিটি ticket-এ outcome, dependencies, একজন Owner, একজন reviewer, likely file ownership ও acceptance cases লিখুন। Board `Backlog → Ready → In Progress → Review → QA → Done`। Contract freeze হলে B data ও policies, C API contract ও services, D Vue mock UI, A seeds ও release QA একসঙ্গে কাজ করবেন। প্রতিটি endpoint প্রস্তুত হলে D ওই flow live API-তে নেবেন।

| Track | প্রস্তাবিত এলাকা |
| --- | --- |
| A | Upstream tracking, build/deployment, docs, orchestration, baseline `AGENTS.md` tailoring |
| B | `db/migrate/`, account authorization/policies, Active Storage boundary, model and security specs |
| C | Rails account controllers, serializers/views, business services, jobs, request specs |
| D | Existing Vue dashboard routes, reusable components, API clients, i18n ও UI tests |

Exact file paths audit-এ freeze করুন। Shared `config/routes.rb`, model ও Vue navigation changes আগে coordinate করুন। Native Chatwoot coding conventions ব্যবহার করুন। AI coding agent-কে সংশ্লিষ্ট files পড়তে দিন, ছোট proposed change ও checks review করুন, তারপর agreed files implement ও verify করে human review দিন।

## Git, validation ও evidence

- `upstream` original Chatwoot। `origin` Team Calcium Plugent। `main` accepted releases। Phase 1 integration `phase-1/foundation`। Short feature branches থেকে PR করুন। Later phase branch names A শুরুতে ঠিক করবেন।
- PR body-তে user behavior, tracked ticket, acceptance steps, contract change, relevant screenshot এবং reviewer। Current repo `AGENTS.md`-এর PR tracker convention যাচাই করে fork-এর নিয়ম লিখুন।
- রিলিজে pinned toolchain থেকে relevant `bundle exec rspec ...`, `bundle exec rubocop ...`, `pnpm test ...`, scoped ESLint, build ও actual Playwright/browser flow evidence। Exact scripts selected release/CI workflow থেকে নিন। Evidence-এ command, commit, environment, result ও failing case দিন।
- যে কাজের ব্যবহারকারী আছে তার জন্য browser proof। Tenant sensitive feature-এ anonymous, Tenant A, Tenant B ও Staff cases। Async কাজের জন্য duplicate/restart/failure tests। Build বা test-এর green status দিয়ে outside provider readiness ধরে নেবেন না।
- প্রতিদিন তিনটি তথ্য দিন। Evidence-সহ কী শেষ, আজ কোন ticket, এবং blocker কে সমাধান করছেন।

## চারজন কীভাবে বাংলা CSV feature শেষ করবেন

A দশটি product row-এর fixture দেবেন, যেখানে দুইটি invalid price এবং একটি duplicate SKU। B tenant ownership ও unique SKU rule স্থির করবেন। C preview এবং confirm-এ validation ও counts দেবেন। D errors table, confirm ও final summary দেখাবেন। A merged revision staging-এ দেবেন। A ও D Windows Excel Bangla round trip, expected valid imports, duplicate confirm এবং account isolation যাচাই করবেন।

## প্রতিটি phase-এর handoff

1. A accepted commit, release tag/identifier এবং exact local/staging setup লিখবেন।
2. Track owners একটি working demo, checks এবং known limits review করবেন। Build, QA, DB change এবং external provider proof যেখানে প্রযোজ্য আলাদা লিখুন।
3. পরের phase-এর contract, fixtures, data dependencies ও external approval status team board-এ link করুন।
4. Deploy-এর আগে database backup, migration compatibility, worker/queue ও object storage verification করুন। Rollback-এ আগের compatible app image, feature disable, replay/reconciliation এবং DB restore decision owner লিখুন। Confirmed orders ও historical messages সংরক্ষণ করুন।
