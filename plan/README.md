# Plugent এর চার ফেজের Execution Plan

Team Calcium চারজন মিলে Chatwoot Community Edition-এর ওপর Plugent তৈরি করবে। Owner দোকান, পণ্য ও FAQ সেটআপ করবেন। পরে AI ওই তথ্য দিয়ে প্রশ্নের উত্তর দেবে, Staff একই Inbox থেকে কথোপকথন সামলাবেন, আর ক্রেতা চ্যাটে COD অর্ডার বা সার্ভিস বুকিং নিশ্চিত করতে পারবেন।

## চার ফেজ এক নজরে

| ফেজ | ডেমোতে যা চলবে | শুরুর শর্ত |
| --- | --- | --- |
| [১. Foundation ও Business Setup](01-foundation.md) | দুই দোকান আলাদা account-এ Wizard শেষ করবে, বাংলা CSV দিয়ে পণ্য তুলবে ও FAQ যোগ করবে | A–D নির্ধারণ এবং ৪৮ ঘণ্টার startup ও audit gate শুরু |
| [২. AI Sales Assistant ও Product Discovery](02-ai-product-discovery.md) | Dashboard Test Chat-এ বাংলা, ইংরেজি ও Banglish, নাম/SKU এবং ছবি দিয়ে পণ্য খোঁজা | ফেজ ১ পাস, catalogue ও knowledge contract স্থির |
| [৩. Meta Channels ও Human Handoff](03-meta-inbox-handoff.md) | Messenger, Instagram ও WhatsApp Cloud-এর বাস্তব বার্তা Inbox-এ আসে, AI ও Staff একই thread-এ কাজ করেন | ফেজ ২ পাস, provider test assets ও প্রয়োজনীয় অনুমতি |
| [৪. Orders, Receipts ও Pilot](04-orders-pilot.md) | চ্যাটে COD বা booking, confirmed stock বা slot, বাংলা/ইংরেজি receipt, order dashboard ও দুই ব্যবসার pilot | ফেজ ৩ পাস, pilot businesses ও channels প্রস্তুত |

ফেজ ১-এর লক্ষ্য ১০ কর্মদিবস। ফেজ ২–৪-এর সময় ফেজ ১-এর delivery speed, দলের availability ও Meta approval দেখে নির্ধারণ করুন। কাজ করা demo ও acceptance evidence দেখে প্রতিটি ফেজ শেষ হবে। Meta preparation ফেজ ১ থেকেই পাশাপাশি চলবে।

[Phase 1-এর চারজনের dependency roadmap](01-foundation.md) · [System design](10-phase-1-system-design.md) · [Independent design review](11-phase-1-design-review.md) · [Requirements map](09-requirements-traceability.md)

## কোন architecture ধরে কাজ হবে

Team repo হবে **Chatwoot CE থেকে তৈরি একটি fork**। Vue dashboard, Rails backend, PostgreSQL, Redis, Sidekiq এবং Active Storage থাকবে। Rails ও Sidekiq একই application-এর আলাদা process। একটি Plugent business-এর জন্য একটি Chatwoot `Account` ব্যবহার করার প্রস্তাব Gate 1-এ যাচাই করুন। Account membership থেকেই tenant context আসবে।

```mermaid
flowchart LR
  Customer["Customer: Messenger / Instagram / WhatsApp"] <-->|"Official Meta channels"| Inbox["Chatwoot channels and unified Inbox"]
  Staff["Business Owner / Staff"] --> Vue["Chatwoot Vue dashboard and Plugent screens"]
  Vue <--> Rails["Same Rails app: Account and Plugent business modules"]
  Inbox <--> Rails
  Rails <--> DB["PostgreSQL: account-scoped data"]
  Rails --> Jobs["Sidekiq and Redis"]
  Rails --> Media["Private media storage"]
  Jobs --> Model["Approved AI provider, from Phase 2"]
```

উদাহরণ হিসেবে ক্রেতা Messenger-এ লিখলেন, “কালো শার্ট আছে?” Chatwoot সঠিক Account-এর Inbox-এ মেসেজ রাখবে। Plugent শুধু ওই দোকানের visible items থেকে সাইজ, বর্তমান দাম ও stock বের করে উত্তর দেবে। ক্রেতা মানুষ চাইলে ওই conversation-এ AI pause হবে এবং Staff native Inbox থেকে উত্তর দেবেন।

Plugent-এর release-এ paid Chatwoot features থাকবে না। Chatwoot CE core pin করে নিজেদের image deploy করব। নিজস্ব AI tools Gemini দিয়ে চলবে। Phone voice আলাদা add-on, একই business tools ব্যবহার করবে। [CE independence](07-community-edition-independence.md) · [AI, voice ও deployment](08-ai-voice-and-deployment.md)

## চারজনের স্থায়ী দায়িত্ব

| Track | প্রধান মালিকানা | অন্যদের যা দেবেন |
| --- | --- | --- |
| A | Team Lead, source baseline, infra, Meta, template fixtures, release ও QA coordination | Reproducible setup, PR review, fixture set, gates ও release evidence |
| B | PostgreSQL, account authorization, private media ও security | Migrations, permission matrix, storage interfaces ও isolation evidence |
| C | Rails APIs, catalogue/CSV, AI workflow, channels adapter ও order core | Agreed JSON responses, services, jobs ও integration evidence |
| D | Vue wizard, catalogue, test chat ও orders UI, browser QA | Account-scoped responsive dashboard, contract mocks ও real browser evidence |

A–D ভূমিকার নাম। QA কাজ A–D-এর মধ্যে ভাগ করা হয়েছে। Team Lead নাম ও reviewer নির্ধারণ করবেন। প্রতিটি developer নিজের changes যাচাই করবেন। B ও C shared model/policy/service edit হলে আগে ঠিক করবেন কার PR-এ বদল যাবে।

## Scope, sources ও decisions

- **Working baseline।** আপনার পেস্ট করা chat Chatwoot fork-এর পথ বেছে নেয়। সেই পথ অনুসরণ করে Word plan-এর product scope, চার ফেজ, ৪৮ ঘণ্টার gate এবং দুই ব্যবসার demo রাখা হয়েছে। Word plan-এর Chatty/FastAPI/Supabase-specific setup এবং অন্য আলোচনার পৃথক FastAPI + CE architecture তুলনা হিসেবে রাখা হয়েছে। [Source ও Codebase Review](05-source-code-review.md)
- **Scope।** সাধারণ product photo search ফেজ ২-এ থাকবে। Virtual Try-On, Wear/Place, online payment, courier automation, broadcasts ও native mobile app এই roadmap-এর বাইরে।
- **ফেজ ১-এ freeze।** Baseline tag/commit, CE distribution route, এক Account ↔ এক business, Owner/Staff matrix, private media, SKU/stock/quote/CSV rules এবং wizard/API contract।
- **পরে freeze।** ফেজ ২-এ AI provider, model, search ও eval criteria। ফেজ ৩-এ provider access, handoff race ও resume rule। ফেজ ৪-এ order/booking state, cancellation, pilot metrics ও operational owner।

**প্রথম milestone।** একজন Owner সাইন ইন করে নিজের Account-এ প্রথম পণ্য যোগ করে dashboard-এ দেখবেন। দ্বিতীয় Account পণ্যটি দেখতে বা বদলাতে পারবে না। [ফেজ ১](01-foundation.md) এবং [Team Delivery Playbook](06-delivery-playbook.md) থেকে ticket ও evidence প্রস্তুত করুন।
