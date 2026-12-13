# Plugent requirements থেকে চার ফেজের কাজ

> **Requirement mapping.** [Current team status](../docs/team/STATUS.md#start-here) · [Remaining Phase 2 plan](phase-2-remaining.md) · [Open issues](../docs/team/OPEN_ISSUES.md)

**Requirements baseline:** [Plugent Main SRS by Team Pointfex](<Plugent Main SRS by Team Pointfex.md>). Check in-scope SRS IDs and acceptance evidence before marking a phase, MVP or handoff complete.

## Current changes from SRS v1.2

Read these changes first. This section supersedes the historic scope notes below where they differ. The Main SRS is the active baseline. The Word draft is historical.

| SRS reference | Current decision and evidence |
| --- | --- |
| §3.3, IF-06/IF-07, DATA-01, NFR-07/08 | Team-owned CE fork with Rails/Vue and native Account membership. Keep PostgreSQL RLS for new tenant tables, a restricted runtime role, authorization and tenant tests. A/B approve the authentication change. Gate 1 used a disposable RLS probe. Phase 1 must implement and prove catalogue RLS. |
| FR-09–20, FR-25 | Phase 2 starts with grounded multilingual dashboard Test Chat and verified read-only tools, including name/SKU discovery, photo matching and in-catalogue suggestions. Phase 3 connects live channels. |
| FR-21–24, FR-26, AC-04, NFR-02 | Wear/Place and generated preview features are dropped, including variant and combination preview. Remove try-on-only acceptance from the active release scope. Keep quota and cost evidence for the retained model and photo matching paths under FR-27/NFR-14. |
| FR-39–41, §7.7 | Phase 3 retains waiting alerts, manual takeover, configured automatic return or indefinite human control. Test timer expiry, explicit resume and suppression of stale AI sends. |
| FR-28–35, §7.8, AC-05 | Phase 4 implements COD orders, bookings and receipts. Explicit customer confirmation creates Pending, then the owner accepts to Confirmed. Preserve transition history, replay protection, exact totals, cancellation and stock consistency. |
| FR-44–47 | Follow-up automation is conditional scope. Whenever enabled, apply channel rules, opt-outs, stop after order or booking and log delivery decisions. |
| Schedule and success criteria | Four evidence-gated phases, four named track assignments, dates and provider approvals reviewed by the team. Keep applicable safety, performance and acceptance criteria alongside the tickets. |

[Scope and roadmap](README.md) · [Gate 1 evidence](gate-1/GO-NO-GO.md)

The tables below preserve the earlier Word execution-plan mapping for historical context. P1–P4 and CE/AI/DEP/V IDs are team backlog IDs. Active product scope comes from the Main SRS.

**পড়ার নিয়ম।** নিচের Gate-গুলো ভবিষ্যৎ কাজের acceptance evidence। Table-এ যা আছে সেগুলোকে implemented বা passed ধরে নেওয়া যাবে না। The Main SRS defines scope for Phases 2–4. বিস্তারিত technical rules/edge cases ওই phase page-এ proposed acceptance।

## ফেজ ১ · Foundation ও Business Setup

| Word source | Requirement | Backlog ও lead | Pass করার প্রমাণ |
| --- | --- | --- | --- |
| §3–5, §19 | এক foundation, upstream history, license check, ৪৮ ঘণ্টায় Go/No-Go, audit ও contract | P1-01–04 · A | Stable CE SHA, clean browser/API/DB/worker startup, signup/session refresh, second machine run, audit/contract, branch/PR rules, actual blocker বা pass report |
| §4, §6 | Credential separation ও Meta preparation | P1-05, DEP-01 · A/B | Secret-free setup record, dev/staging/prod boundary, Meta app/portfolio ownership, assets, verification ও review state। Catalogue MVP-র gate Meta approval-এর অপেক্ষায় থাকবে না। |
| §7.1–7.5, §15 | Account/tenant isolation, Owner/Staff, money/time, private images | P1-03, P1-06/09/10/12 · B | Account id বদলালেও access blocked। দুই tenant-এর catalogue, knowledge, settings ও file read/write/delete denial। Staff owner-only write 403 বা contract অনুযায়ী denial। Exact BDT, UTC storage ও Dhaka display। §7.4 implementation decision আলাদা record। |
| §8.1–8.2 | Signup → business type → catalogue/CSV → knowledge → settings। ছয় templates ও saved wizard progress | P1-06/08/11/14 · D/A | Refresh ও sign-in-এর পরে selected template এবং progress থাকে। প্রতিটি template-এর fields/CSV দেখানো যায়। Connect ও Test/Go Live উপযুক্ত ফেজের placeholders। |
| §8.3, §8.6 | Product/service CRUD, type, SKU, category, variants, custom fields, visibility, price/stock/images ও readiness | P1-07/08/10 · C/D | Owner add → list → edit → hide → delete চালান। Tracked stock negative নয়। Required data missing হলে readiness দেখায়, valid quote-based service আটকে যায় না। |
| §8.4, §15 | ছয় template-এর Bangla CSV, preview/confirm, valid rows only | P1-13 · C, A and D verify | Actual Windows Excel round trip। BOM, invalid encoding, malformed row, missing name, invalid price/stock এবং duplicate SKU। Row/field/reason, preview-তে zero writes, confirmed valid imports, exact BDT ও safe replay। |
| §8.5–9 | Private FAQ, policy, hours, delivery information, active/inactive ও settings | P1-12 · C/D, B reviews | Data save/load, deactivate, account scope ও Owner setting permission। Contract-এ routes, fields, errors ও fixtures আছে। |
| §10–15, §19–20 | Word-এর ৫ track এখন চারজনের মধ্যে ভাগ, PR/DoD, real API, 360 px, two-business acceptance ও release | P1-04/09/14/15 · A, D browser QA | আলাদা Owner সহ দুই ব্যবসা flow চালায়, এক Staff denial দেখায়। Build/lint/tests, desktop ও 360 px demo, exact SHA ও `v0.1-phase1-mvp` release। |

**শুরুর ক্রম।** দিন ১–২ audit ও Gate 1 → দিন ৩–৫ প্রথম product create/list ও tenant denial → দিন ৬–৮ বাকি catalogue, CSV, knowledge ও wizard → দিন ৯–১০ full QA ও demo। ১০ কর্মদিবস §14-এর planning target। [ফেজ ১ tickets ও Gate 1](01-foundation.md)

## ফেজ ২ · AI Sales Assistant ও Product Discovery

| Word source | Requirement | Backlog ও lead | Pass করার প্রমাণ |
| --- | --- | --- | --- |
| §2, §8.1 ও §8.5 | Dashboard Test Chat, active FAQ/policy ও visible catalogue | P2-01/02/05, AI-01/04 · C/D | Owner নিজের ব্যবসায় Test Chat চালান। Published/active source ও product records দেখা যায়। Inactive FAQ, hidden product ও অন্য account-এর data উত্তর থেকে বাদ। |
| §2 | বাংলা, English, Banglish | P2-01/03/06, AI-02/03 · C, A and D verify | তিন ভাষায় expected factual answers ও fallback। Alias/SKU, বাংলা অঙ্ক, mixed-script ও price-change retest। |
| §2 | SKU/name lookup ও product recommendation | P2-02/03 · B/C | Query সঠিক variant খুঁজে দেয়। দাম ও stock DB থেকে আসে। Unavailable বা unknown result-এ তা জানায়। |
| §1.2, §2 | Photo থেকে matching/similar product search | P2-04/05 · C/D | Relevant match, no-match, private upload এবং account isolation। Virtual Try-On ফেজের বাইরে। |

**ফেজ ৩ handoff।** Accepted evaluation set, tenant lookup, response/tool schema, fallback ও lead-approved model configuration। Actual customer channel এখনো connect হবে না। [ফেজ ২ tickets ও demo](02-ai-product-discovery.md)

## ফেজ ৩ · Official Meta Channels ও Human Handoff

| Word source | Requirement | Backlog ও lead | Pass করার প্রমাণ |
| --- | --- | --- | --- |
| §2, §6 | Official WhatsApp Cloud API, Messenger, Instagram ও webhooks | P3-01–03/06, DEP-02 · A/C | তিন channel-এ বাস্তব test message received/replied। Auth/provider asset, signature ও account routing proof। Duplicate/retry একাধিক reply পাঠায় না। |
| §2 | Unified Inbox ও conversation history | P3-03/05/06 · C/D | Staff নিজের Account-এর message history, assignment ও manual reply ব্যবহার করেন। অন্য Account blocked। |
| §2 | Staff takeover, AI pause/resume | P3-04/06 · C/D | Takeover-এর আগে শুরু হওয়া pending AI reply suppress হয়। Staff reply loop করে না। Agreed resume rule ও out-of-window behavior test। |

**ফেজ ৪ handoff।** Accepted channel-by-channel evidence, messaging window/media matrix, permissions ও handoff contract। যে channel-এর বাস্তব approval/coverage বাকি, সেটি pending থাকবে। [ফেজ ৩ tickets ও demo](03-meta-inbox-handoff.md)

## ফেজ ৪ · Orders, Receipts ও Pilot

| Word source | Requirement | Backlog ও lead | Pass করার প্রমাণ |
| --- | --- | --- | --- |
| §2 | Chat-এ COD order বা service booking, customer details, price/stock/slot ও explicit confirm | P4-01–03 · B/C | Customer summary দেখে নতুন confirmation দেন। Price/availability বদলালে নতুন summary। শেষ item বা একই slot-এ race test। |
| §2 | Idempotent order creation | P4-02/03 · B/C | একই confirm/retry-এ একই order result। একবার stock adjustment, একটি booking, persisted snapshot ও status। |
| §2 | বাংলা/English receipt, orders dashboard এবং basic analytics | P4-04/05 · C/D/C | Exact BDT ও bilingual specimen। Channel delivery/failure evidence, receipt retry-তে নতুন order হয় না। Owner order list/status/counts দেখেন। |
| §2 | দুই business pilot | P4-06, DEP-03 · A/D | দুই ব্যবসার end-to-end দেখা, acceptance issues, rollback/restore evidence এবং sign-off। Online payments, courier booking automation, broadcasts ও native mobile app এই roadmap-এর বাইরে। |

**চার ফেজের release evidence।** Owner, exact commit, environment, test result, runnable demo এবং unresolved issues প্রতি gate-এ লিখুন। ক্যালেন্ডার অনুযায়ী কোনো milestone mark complete করবেন না। [ফেজ ৪ tickets ও pilot](04-orders-pilot.md)

## Word plan, পরের chat ও খোলা সিদ্ধান্ত

| বিষয় | কোন evidence প্রযোজ্য | Plan decision |
| --- | --- | --- |
| Foundation | Word §3–5 Chatty এবং FastAPI fallback প্রস্তাব করে। পরের Plugent chat native Chatwoot fork ধরে। | বর্তমান working baseline Chatwoot CE / Rails / Vue। Word-এর setup commands ওই foundation-এর জন্য গ্রহণ করা হয়নি। A audit-এ architecture change record করবেন। |
| DB RLS | Word §7.4 explicitly tenant table RLS ও authenticated JWT বলে। বর্তমান Chatwoot প্রস্তাবে Rails account policy ও scoped queries আছে। | **Open deviation।** A/B Gate 1-এ DB-level RLS রাখা হবে, নাকি documented requirement change গ্রহণ হবে তা freeze করবেন। Rails proof-কে RLS proof হিসেবে ব্যবহার করা যাবে না। উভয় ক্ষেত্রেই cross-account API/database/media tests চাই। |
| Paid CE dependencies | পরের user direction থেকে paid Chatwoot feature বাদ ও Plugent-owned tools। | CE-01–05। Phase 1-এ CE baseline ও basic Hub-outage smoke, Phase 3-এ enabled channels-এর runtime proof। [CE plan](07-community-edition-independence.md) |
| Gemini, deployment ও phone voice | পরের chat ও technical plan। Word §2 phone calling-কে চার MVP-র শর্ত হিসেবে তালিকাভুক্ত করেনি। | Phase 2-এ server-side provider ও staging foundation। Voice V-01 feasibility test এবং Phase 4-এ V-02/03 optional inbound pilot আলাদা gate। বাংলা/Banglish text requirement প্রতিস্থাপন করবে না। [AI, voice ও deployment](08-ai-voice-and-deployment.md) |
| Formal SRS version | Team Pointfex Markdown SRS v1.3. | Use its requirement IDs and acceptance criteria as the active reference. |
