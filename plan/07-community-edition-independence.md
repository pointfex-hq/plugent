# Chatwoot CE boundary ও স্বাধীনভাবে চালানোর পরিকল্পনা

> **Community Edition boundaries.** [Current team status](../docs/team/STATUS.md#start-here) · [Remaining Phase 2 plan](phase-2-remaining.md) · [Open issues](../docs/team/OPEN_ISSUES.md)

**Requirements baseline:** [Plugent Main SRS by Team Pointfex](<Plugent Main SRS by Team Pointfex.md>). Check in-scope SRS IDs and acceptance evidence before marking a phase, MVP or handoff complete.

## Current review baseline

The team-built candidate passed the [local Gate 1 run](gate-1/GO-NO-GO.md) on an internal network. The browser walkthrough recorded zero external hosts. Known Hub registration, version checks and push relay calls were removed along with hosted support UI. Build package registries remain inputs. Phase 3 still needs actual channel tests.

Plugent-এর Accounts, Inbox, Conversations, basic roles এবং supported channels-এর জন্য pinned Chatwoot CE code ব্যবহার হবে। Plugent-এর AI, product knowledge, orders, phone voice এবং business permissions নিজেদের application code ও data দিয়ে চলবে। Team-owned repo, image registry, app hostname, database ও provider accounts রাখুন।

## কোন paid feature release-এ থাকবে না

| Chatwoot paid capability | Plugent-এর ব্যবস্থা |
| --- | --- |
| Captain AI, AI Copilot ও paid AI knowledge | Phase 2-এ Plugent-এর নিজস্ব Rails assistant, private knowledge, catalogue lookup এবং Gemini adapter। |
| Paid native voice | Phase 4-এর optional inbound phone pilot-এ Plugent voice gateway, telephony account এবং একই business tools। |
| Paid custom branding ও custom roles | MIT core template/component-এ নিজস্ব original branding, existing basic Administrator/Agent থেকে Plugent Owner/Staff policy। Copyright ও license notices রাখুন। |
| Paid SSO/SAML, SLA, audit logs, agent capacity ও premium support | Launch scope-এ paid capability নেই। Plugent-এর দরকারি order/handoff action history আমরা ওই modules-এ রাখব। SSO/SLA বা routing capacity ভবিষ্যতে দরকার হলে পৃথক product spec। |

Paid তালিকা pinned source এবং [Chatwoot self-hosted plans](https://www.chatwoot.com/pricing/self-hosted-plans) মিলিয়ে প্রতি upstream upgrade-এ যাচাই করুন। Paid routes, buttons, premium signup, token, billing/activation flow এবং Enterprise-only jobs Plugent release-এ থাকবে না। কোনো premium implementation কপি বা entitlement bypass করে এই কাজ করবেন না। CE build-এ upstream packaging pattern অনুসরণ করুন। [MIT scope](https://github.com/chatwoot/chatwoot/blob/v4.20.3/LICENSE), [CE build workflow](https://github.com/chatwoot/chatwoot/blob/v4.20.3/.github/workflows/publish_foss_docker.yml)

## বাস্তব dependency

| যদি | Plugent-এর প্রভাব | কীভাবে কমাব |
| --- | --- | --- |
| Chatwoot ভবিষ্যতে নতুন release-এর দাম বা license বদলায় | ইতিমধ্যে MIT-এ পাওয়া pinned core version-এর license terms মেনে চালানোর অধিকার থাকে। ভবিষ্যৎ version বা service স্বয়ংক্রিয়ভাবে পাওয়া যাবে না। | Current source + notices, build lockfiles ও নিজের image রেখে upgrade review। |
| Chatwoot upstream development বা registry বন্ধ হয় | নিজের তৈরি, নিজে host করা build চলতে পারে। পরের security update, dependency bumps ও Meta channel compatibility আমাদের দায়িত্ব। | Source ও published image নিজের registry-তে রাখুন। Tested restore, rollback এবং security patch owner নির্ধারণ করুন। |
| Chatwoot Hub বন্ধ বা blocked হয় | CE pricing code-এ community locally resolve হয়। তবে source-এ hub ping, optional onboarding registration, support widget ও push relay paths আছে। | Hub-dependent optional calls বাদ বা নিজস্ব provider-এ সরান। `DISABLE_TELEMETRY` একা সব call বন্ধ করে ধরে নেবেন না। Blocked-Hub cold boot ও runtime evidence চাই। |
| Gemini unavailable বা quota শেষ | AI reply, photo indexing ও Gemini Live session থামতে পারে। | Inbox/manual, owner CRUD ও confirmed orders সচল। Staff fallback, bounded retry, provider adapter এবং প্রয়োজন হলে re-index plan। |
| Meta বা phone provider বিচ্ছিন্ন | সেই provider-এর message বা phone traffic প্রভাবিত। | Own provider credentials, per-channel status ও fallback। Incoming phone capture বা handoff আলাদা carrier/telephony dependency। |
| পরে Chatwoot core বদলাতে হয় | Account, Inbox ও Conversation schema/API-তে coupling আছে। | Plugent tables/exports আলাদা namespace-এ। Business tools account context পাবে। Channel bridge core-specific IDs translate করবে। Replacement একটি আলাদা migration। |

Hub evidence: [ChatwootHub source](https://github.com/chatwoot/chatwoot/blob/v4.20.3/lib/chatwoot_hub.rb), [installation onboarding](https://github.com/chatwoot/chatwoot/blob/v4.20.3/app/controllers/installation/onboarding_controller.rb), [push notification service](https://github.com/chatwoot/chatwoot/blob/v4.20.3/app/services/notification/push_notification_service.rb), [new version job](https://github.com/chatwoot/chatwoot/blob/v4.20.3/app/jobs/internal/check_new_versions_job.rb)।

## Delivery tickets ও evidence

| ID | Owner | কাজ ও pass criteria |
| --- | --- | --- |
| CE-01 · Compile ও package | A + B | Pinned MIT core baseline, dependency/license inventory ও notices। CE build context ও deployed image-এ restricted Enterprise code নেই। Web ও worker একই team-owned digest। |
| CE-02 · Product surface audit | A + C/D | Paid routes, settings, upsells ও workers-এর list করে CE user journey-তে সরান। Login, account switching, inbox, catalogue, assistant ও order CE থেকেই কাজ করে। Selected release-এর actual CE test suite ও browser proof। |
| CE-03 · Vendor-outage test | A, D browser evidence | Production-like scheduling সহ staging-এ Chatwoot-owned Hub/support/version egress blocked রেখে fresh startup, signup/reset, দুই Account, catalogue, manual inbox ও staging Meta send/receive verify। Expected enabled providers allowlisted থাকবে। কোনও required path vendor response-এর জন্য আটকে থাকবে না। Unexpected outbound hosts লিখুন। |
| CE-04 · Restore portability | A + B, D witnesses | নিজের source/image থেকে rebuild, PostgreSQL backup restore, private objects restore ও account-scoped export/reimport rehearsal। Exports-এ catalogue, FAQ, orders ও প্রয়োজনীয় contacts/conversations, attachment references এবং formats নথিভুক্ত। |
| CE-05 · Upgrade rule | A + C | নতুন tag auto deploy বন্ধ। Staging core/enterprise diff, migrations, provider integration, tenant/restore এবং CE boundary re-check করে promotion। High-risk patch কে backport করবে তা নির্ধারণ। |

**Gate 1-এ** CE-01 design এবং CE-03-এর baseline start/login/inbox চালান। **প্রতি release-এ** relevant CE-01/02 checks এবং affected CE-03/04 পুনরায় চালান। বর্তমানে এগুলো source-based পরিকল্পনা, installation বা egress test evidence এখনো সংগ্রহ করা হয়নি।
