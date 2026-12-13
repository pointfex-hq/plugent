# Plugent AI, phone voice ও deployment

> **Provider and deployment design baseline.** [Current team status](../docs/team/STATUS.md#start-here) · [Remaining Phase 2 plan](phase-2-remaining.md) · [Open issues](../docs/team/OPEN_ISSUES.md)

**Requirements baseline:** [Plugent Main SRS by Team Pointfex](<Plugent Main SRS by Team Pointfex.md>). Check in-scope SRS IDs and acceptance evidence before marking a phase, MVP or handoff complete.

## Current review baseline

Deliver grounded dashboard Test Chat first, then channels and transactional commerce. Voice remains a future option and virtual try-on is dropped. See [working scope](README.md).

## মালিক কীভাবে AI-কে নিজের ব্যবসা শেখাবেন

Owner setup wizard-এ পণ্য/সার্ভিস, variants, ছবি, BDT দাম, stock, FAQ, policy, hours, delivery charge, language ও tone যোগ করবেন। বাংলা CSV দিয়ে bulk import করতে পারবেন। **Learning flow** হবে Draft → Preview → Test → Publish। Product data save হলে dashboard সঙ্গে সঙ্গে দেখাবে। Retrieval indexing status আলাদা দেখাবে। Index stale বা failed হলে published state ও retry action দেখান। Price ও stock উত্তর দেওয়ার মুহূর্তে DB থেকে পড়ুন। 

Owner আরও একটি ছোট business glossary দিতে পারবেন, যেমন “পাঞ্জাবি”, “panjabi”, “punjabi” এবং SKU-এর দোকানের উচ্চারণ। ভুল উত্তর দেখলে Owner মূল পণ্য/FAQ সংশোধন করবেন বা একটি approved example যোগ করবেন। Plugent relevant sources তুলে Gemini-কে সেই request-এ পাঠাবে। একে retrieval বা RAG বলা হয়। প্রতি ব্যবসায় model fine-tuning চালানোর দরকার নেই। অন্য ব্যবসার content retrieval-এর আগেই বাদ যাবে। Owner instruction price, permission বা refund policy বদলাতে পারবে না।

| Ticket | Owner | প্রমাণ |
| --- | --- | --- |
| AI-01 · Sources, publish ও freshness | B + C, D screens | Direct edit, CSV, glossary, active/published rules, source provenance। Hide/delete হলে ফল থেকে বাদ। Index fail হবার পর safe fallback এবং reindex অভ্যাস। |
| AI-02 · Bangla/Banglish benchmark | D + C | Frozen FAQ/catalogue dataset, native বাংলা, Roman Bangla, Bengali digits, mixed script, district names, product aliases, noisy calls ও change-price regression। |
| AI-03 · Provider boundary | C + B, A deploy | Rails uses one narrow Gemini provider adapter, account-scoped read tools, configurable model IDs, feature switches, quota/rate metrics, secret isolation। |
| AI-04 · Enable and fallback | D + C, A verifies | Owner Test Chat-এ preview, publish, enable, pause এবং Staff fallback। Gemini error/quota simulation। Demo-তে দুই tenant। |

Bangla ও Banglish-এর জন্য app-level normalization, normalized aliases ও ground truth রাখুন। যেমন `nill L size ase?` → নীল, L, availability। একই meaning-এর prompts দিয়ে test করুন, কেবল অনুবাদ match দিয়ে প্রমাণ করবেন না। Voice-এ price, phone, address, quantity, names, accents, line noise এবং অসম্পূর্ণ sentence আলাদা set-এ রাখুন। Google-এর Live language list-এ Bengali (`bn`) আছে। Banglish মিশ্র লেখা, স্থানীয় উচ্চারণ ও phone audio-এর quality selected model অনুযায়ী বদলায়। Release-এর আগে selected model ও actual phone line-এ native speaker evaluation দিন। [Gemini Live supported languages](https://aistudio.google.com/docs/live-api/capabilities#supported-languages)

## Gemini key কোথায় থাকবে ও কী করে

A Google AI Studio/Cloud-এ Plugent project-এর restricted authorization key তৈরি করবেন। Local/staging ও prod আলাদা credentials; production key team-owned project এবং secret manager-এ থাকবে। Rails/Sidekiq-তে `GEMINI_API_KEY` runtime secret হিসাবে দিন। Optional Voice Gateway-এর জন্য পৃথক server key ও usage accounting প্রস্তাব। Owner dashboard key দেখবে না। Browser, source, container image, URL, logs, vector table বা prompt-এ key দেবেন না। Usage budget alerts, per-account request/audio limits, rotation এবং revocation drill থাকবে। Browser direct live microphone prototype বেছে নিলে server-issued short-lived Live token ব্যবহার করুন। Phone gateway-এর server-to-server path-এ সেই browser token প্রয়োজন হয় না। [Gemini API keys](https://ai.google.dev/gemini-api/docs/api-key), [ephemeral tokens](https://ai.google.dev/gemini-api/docs/ephemeral-tokens)

1. Owner publish বা buyer query → Rails account resolve করে। Job catalogue photo/knowledge পাঠিয়ে approved embedding model থেকে vector পেলে PostgreSQL pgvector-এ store করে।
2. Buyer message আসে → Rails current facts, relevant source ও allowed tool definitions নিয়ে Gemini request করে। Key Google authenticate করতে ব্যবহার হয়।
3. Gemini tool call চাইলে Rails account/permissions recheck করে approved lookup চালায় এবং ফল ফেরায়। Server-confirmed product, stock, দাম ও order rules দিয়ে final output validate হয়।
4. Chatwoot native adapter reply deliver করে। Phone gateway Gemini Live audio stream চালালে একই tools Rails API থেকে যায়। Out-of-scope, timeout বা quota হলে Staff fallback।

| এক Gemini API credential profile দিয়ে, model ও quota থাকলে | Plugent বা অন্য service থেকে |
| --- | --- |
| বাংলা/Banglish text understanding ও answer generation, uploaded image interpretation, multimodal embeddings, tool-call requests, compatible model-এ Live audio ও transcript capability | Account login/permissions, RAG index/query/store, current price/stock, safe actions/orders, web hosting, storage, channel delivery, actual phone number/phone minutes, Redis, billing controls ও monitoring |

একটি key development proof-এর AI অংশের জন্য যথেষ্ট হতে পারে। একই key-এর ক্ষমতা selected model/tier/region/API access-এর ওপর নির্ভর করে। দুইটি key একই Cloud project-এ থাকলে আলাদা quota ধরে নেবেন না। Real pilot-এর customer messages/photos/audio ব্যবহারের আগে প্রয়োজনে paid usage tier ও Google-এর data terms review করুন। [Models ও API pricing](https://ai.google.dev/gemini-api/docs/pricing), [multimodal embeddings](https://aistudio.google.com/docs/embeddings), [Gemini API terms](https://ai.google.dev/gemini-api/terms)

## Phone voice agent · ধাপে ধাপে

সাধারণ ফোনে কল আসার path: **Phone number → telephony provider/SIP → Plugent Voice Gateway (WSS) → Gemini Live → same Rails business tools → audio back to caller**। Chatwoot-এর paid calling ব্যবহার করা হবে না। Bangladesh number ও call routing availability provider account ও country rules দেখে verify করুন। Twilio Media Streams একটি testable option, confirmed local number choice নয়। [Twilio Media Streams](https://www.twilio.com/docs/voice/media-streams), [Bangladesh number requirements](https://static0.twilio.com/en-us/guidelines/bd/regulatory)

| Stage | Owner | Scope ও proof |
| --- | --- | --- |
| V-01 · Voice proof, Phase 2 exit-এর পর | C + D | Browser mic বা dev Live session দিয়ে Bangla/Banglish spoken FAQ ও product lookup। Media latency, accent/number recognition, interruption ও disconnect-এর ফল লিখুন। |
| V-02 · Inbound pilot, Phase 4 extension | A telephony, C gateway, B access, D test | একটি test inbound number, server-issued call session, called-number থেকে Account resolve, signed provider webhook, audio bridge/transcode, room noise, interruption, transfer এবং model offline failover। FAQs/hours/product lookup read-only। |
| V-03 · Pilot exit | A + D | Real handset tests, first audible response latency, critical names/numbers accuracy, dropped calls, recovery, concurrency এবং cost/minute। Separate voice release decision। Voice disconnect বা provider failure-এ Staff transfer বা callback option যাচাই। |

ফোনে real-time audio streaming, resampling, caller interruption, duplicate events ও মানুষে transfer-এর কারণে এটি সাধারণ text chat-এর চেয়ে বেশি কাজ। Call transcript summary চাইলে নিজের Inbox-এ account-scoped record রাখুন। Audio recording দরকার হলে consent, retention ও role access স্থির করুন। Voice order/booking পরে, যখন spoken confirmation, caller verification, retry এবং idempotency test pass হবে। Outbound calling আলাদা scope ও provider consent review। Voice gates core four phase acceptance আটকে রাখবে না।

## Deployment diagram

```mermaid
flowchart LR
  Owner["Owner / Staff browser"] --> Proxy["HTTPS domain and reverse proxy"]
  Meta["Messenger / Instagram / WhatsApp"] <-->|"Webhook and reply"| Proxy
  Proxy --> Web["App host: Rails web + built Vue assets"]
  Web <--> PG["Managed PostgreSQL + pgvector"]
  Web <--> Blob["Private object storage"]
  Web <--> Redis["Private Redis"]
  Redis <--> Worker["App host: Sidekiq worker"]
  Worker <--> PG
  Worker --> Gemini["Google Gemini API: text, vision, embeddings"]
  Web --> Gemini
  Web --> SMTP["Email provider: confirmation and reset"]
  Caller["Customer phone"] <--> Carrier["Phone provider / SIP"]
  Carrier <-->|"Secure audio streaming"| Voice["Voice host: persistent gateway"]
  Voice <-->|"Scoped business tools"| Web
  Voice <-->|"Live audio"| Gemini
```

| Part | Pilot location ও decision |
| --- | --- |
| Rails + Vue + Sidekiq | One Linux VM/always-on container host managed by Team Calcium। Web ও worker একই pinned CE image-এর আলাদা process। Vue built assets Rails/HTTPS domain থেকে যাবে। |
| Database | প্রতি environment-এ একটি PostgreSQL DB, Chatwoot + Plugent tables এবং pgvector। Supabase চাইলে **একটি project per environment** PostgreSQL ও compatible private object storage দিতে পারে। Standing Rails connection-এর জন্য TLS direct অথবা verified session pooler। Port/network, extension enable, migration privileges, connection pool budget এবং restore rehearsal আগে চালান। |
| Redis + uploads | Redis একই VM-এর private service বা managed private Redis। Uploads Active Storage + private S3-compatible bucket। Supabase Storage নিলে upload, read, signed URL, delete, backup and restore verify। Server S3 credentials দিয়ে access হলে tenant authorization Rails-এ enforce করুন। |
| External accounts | Meta messaging, Gemini, SMTP এবং পরে phone provider তাদের নিজস্ব service-এ। Voice gateway long-lived WebSocket সক্ষম host-এ, প্রথম pilot-এ existing host-এ আলাদা process চলতে পারে। Latency/load দেখলে আলাদা করুন। |

**Supabase-এর উত্তর।** একটি production Supabase project সব production business-এর DB ও প্রয়োজনে storage-এর জন্য চলতে পারে। Rails web, Vue hosting, Sidekiq, Redis ও phone bridge-এর জন্য আলাদা runtime লাগে। Native Chatwoot login থাকলে Supabase Auth নিতে হবে না। Staging/dev credentials এবং production data পৃথক রাখুন। PostgreSQL backup এবং media objects আলাদাভাবে restore করতে হবে। একজন ব্যবসার জন্য আলাদা project খুলতে হবে না। [Supabase database connections](https://supabase.com/docs/guides/database/connecting-to-postgres), [S3 compatibility](https://supabase.com/docs/guides/storage/s3/compatibility)

| Deployment gate | Owner | প্রথম বাস্তব প্রমাণ |
| --- | --- | --- |
| DEP-01 · Staging | A + B | Team-owned image, HTTPS, boot, migrate, queue, SMTP sign-up/reset, private upload, DB/Redis health এবং backup restore। |
| DEP-02 · Public channels | A + C + D | Provider callback verification, three real test channels, manual fallback, signed events ও tenant tests। |
| DEP-03 · Production pilot | A + B + D | Separate secrets, log redaction, worker backlog, app/DB health, AI latency/usage, backup recovery এবং accepted release rollback। |
| DEP-04 · Optional voice | A + C + D | Real inbound phone, instrumented WebSocket, bridge stability, signed inbound call flow এবং verified fallback। |
