# PLUGENT — INDEPENDENT FORENSIC CODEBASE & DOCUMENTATION AUDIT

- **Repository:** `plugent` (`PlugentBrain/` + `docs/` + `plan/`)
- **Audited Git Baseline:** `HEAD` = `c0e0ab8` (`feature/next-improvement` / `dev` / `origin/dev`, `fix(plugent): harden Phase 2 previews and acceptance gates`), compared against upstream Chatwoot CE import commit `0bd9c18` (`Import verified PlugentBrain Community Edition source`).
- **Audit Scope & Evidence Standard:** Independent forensic inspection of repository code, database schemas/migrations/RLS, frontend Vue workspace, Docker/deployment configs, live Chatwoot channel pipelines, test suites, and all project-authored documentation (including Main SRS v1.3). Every claim distinguishes `VERIFIED IMPLEMENTATION`, `DOCUMENTED REQUIREMENT`, `PROPOSED DESIGN`, `PARTIAL IMPLEMENTATION`, `UNVERIFIABLE`, and `POTENTIAL RISK`. All credentials/API keys are redacted.

---

## A. Executive Summary

### What Plugent Actually Is Today (`VERIFIED IMPLEMENTATION`)
Plugent is a **source-forked Chatwoot Community Edition (`v4.20.3-ce`, Rails 8.0.5.2, Ruby 3.4.13, Vue 3.5, Vite 6, PostgreSQL 16 + `pgvector`, Redis, Sidekiq)** modular monolith inside `PlugentBrain/`, augmented with:
1. Seven PostgreSQL tables under a dedicated `plugent` schema protected by `ENABLE` + `FORCE ROW LEVEL SECURITY`.
2. Nine owner/staff REST API controllers mounted under `/api/v1/accounts/:account_id/plugent/*` and five Vue 3 dashboard routes (Setup, Catalogue, Catalogue Details, Catalogue Import, Owner Test Chat).
3. A **deterministic regex-and-template Owner Test Chat preview engine** (`Plugent::Assistant::GroundedReply`, `Router`, `Interpreter`, `Retrieval`, `ReplyTemplates`) with an **optional, disabled-by-default** single-shot structured LLM adapter (Gemini `gemini-3.1-flash-lite` or Groq `openai/gpt-oss-20b`).
4. An optional local Python **CLIP ViT-B/32 ONNX** image-embedding microservice (`PlugentBrain/docker/plugent-photo/encoder.py`) used solely for visual product-photo matching via `pgvector` cosine distance.

### Real Implementation Status (`VERIFIED IMPLEMENTATION`)
1. **Not an agentic AI system.** By default (`plugent.business_settings.model_written_replies = false`), **zero LLM calls occur**. Even when explicitly enabled, the LLM is capped at **at most 1 non-streaming call per turn**, receives **zero conversation history**, **zero shop instructions/tone/personality**, **zero raw product descriptions or custom attributes**, and **zero tool definitions**. It can only emit either a 5-value intent enum (`price|stock|faq|delivery|unknown`) or a JSON array ordering pre-rendered Rails fact placeholders (`{{F1}}`) with hardcoded transition phrases (`TailoredReply::FRAMES`) and hardcoded generic advice (`TailoredReply::ADVICE`).
2. **Zero live customer messaging channels are connected.** None of Chatwoot's Facebook Messenger, Instagram, WhatsApp, or Web Widget incoming message pipelines invoke any `Plugent::*` service or job. The only chat entry point is the authenticated admin-only Owner Test Chat (`POST /api/v1/accounts/:account_id/plugent/test_chat/turns`).
3. **No text RAG, no conversation transcript memory, no orders/bookings/receipts.** `pgvector` is used **exclusively** for 512-dim CLIP image embeddings on `plugent.catalogue_images`. Text lookup uses strict SQL `ILIKE` substring queries and whole-phrase sliding windows. Redis stores at most 4 tiny pointers (`item[:variant]`, `area`, `pair`, `zone_question`) plus `waiting_for_human` — no message history, no partial option memory (e.g., color before size), no long-term customer memory.
4. **Owner-configured business data is largely disconnected from the AI.** `business_settings.instructions` (up to 4,000 chars), `business_settings.tone`, `business_settings.language`, `setup_profiles.template_key`, `catalogue_items.description` (up to 4,000 chars), and `catalogue_items.custom_fields` (`material`, `warranty_months`, `ram_gb`, `allergens`, `shade`, etc.) are stored in PostgreSQL but **never read by the text AI or sent to the LLM** (only `custom_fields['assistant_aliases']` is read during lexical matching and `custom_fields['colour']` during photo matching). Asking about product material triggers a **hardcoded refusal** (`:unknown_attribute`).
5. **Strong PostgreSQL RLS design — but incompatible with live channels and broken in default Compose / photo indexing.** Every `plugent.*` table enforces `FORCE ROW LEVEL SECURITY` requiring `plugent.account_id` AND `plugent.actor_id` (an active `public.account_users` administrator row). This protects owner dashboard APIs under `gate1_runtime`, **but**: (a) cannot process unauthenticated live customer webhooks without a separate runtime context/RLS policy, (b) is bypassed in all three `PlugentBrain/docker-compose*.yaml` files because they connect as `POSTGRES_USER=postgres` (superuser), and (c) `plan/gate-1/phase1-runtime.sql:12` omits `UPDATE` on `plugent.catalogue_images`, breaking photo embedding writes under `gate1_runtime`.
6. **Critical migration, schema-dumper, UI, and test-coverage defects exist in `dev` today.** Fresh `db:migrate` fails with `PG::DuplicateColumn`; `schema_dumper.rb` drops 4 of 9 Plugent schema helpers on the next migration; the Test Chat "Enable assistant" checkbox is purely local client state; and **zero RSpec tests** cover any of the 9 Plugent controllers, 7 Plugent models, 3 Plugent jobs, or PostgreSQL RLS.

---

## B. Actual Technology Stack

Diffing `0bd9c18..HEAD` confirms Plugent added **0 Ruby gems** to `PlugentBrain/Gemfile` and only **1 devDependency** (`"postcss-import": "15.1.0"`) to `PlugentBrain/package.json`. Every other Ruby and JS package is inherited from upstream Chatwoot CE `v4.20.3`.

| Technology / Package | Where Installed | Imported / Referenced in Plugent Code? | Actively Used by Plugent? | Status & Exact Usage |
|---|---|---|---|---|
| **Ruby `3.4.13` / Rails `8.0.5.2`** | `PlugentBrain/Gemfile:3,8` | Yes (`app/**/plugent/**`) | **Actively used** | Modular monolith API controllers, ActiveRecord models, ActiveJob, migrations. |
| **PostgreSQL 16 + `pg` gem** | `PlugentBrain/Gemfile:69`, `docker-compose*.yaml` | Yes (`db/plugent/*`, `app/models/plugent/*`) | **Actively used** | Hosts `public.*` (Chatwoot) and `plugent.*` (7 RLS-enforced tables). |
| **`pgvector` + `neighbor` gems** | `PlugentBrain/Gemfile:198-199` | Yes (`catalogue_image.rb:6`, `photo_matches.rb:107`) | **Actively used (photos ONLY)** | 512-dim CLIP cosine search (`nearest_neighbors(:photo_embedding, ..., distance: 'cosine')`). **NOT used for text RAG, FAQs, or catalogue text.** |
| **`redis` gem** | `PlugentBrain/Gemfile:70` | Yes (`preview_turns.rb`, `preview_photo_payloads.rb`, `conversation_state.rb`, `reply_budget.rb`) | **Actively used** | Direct unpooled `Redis.new` + Lua scripts for preview turns, conversation pointers, rate limits, spend budgets, and separate no-persistence volatile photo Redis. |
| **`sidekiq` + `sidekiq-cron`** | `PlugentBrain/Gemfile:139-141` | Yes (`app/jobs/plugent/*`, `config/schedule.yml:29-32`) | **Actively used** | Runs `PreviewTurnJob`, `IndexCataloguePhotoJob`, and hourly `TrimImportPreviewsJob`. |
| **`ruby-vips` (`libvips`)** | `PlugentBrain/Gemfile:62` (`require: false`) | Yes (`require 'vips'` in `catalogue_image_bytes.rb:3`, `photo_warm_hue.rb:3`) | **Actively used** | JPEG/PNG/WebP magic-byte decode, EXIF stripping, WebP normalization, warm-hue color-conflict heuristic. |
| **Ruby stdlib `net/http`, `csv`, `openssl`, `digest`, `json`, `timeout`** | Ruby 3.4 stdlib | Yes (`provider_adapter.rb`, `gemini.rb`, `groq.rb`, `photo_encoder.rb`, `catalogue_csv.rb`, `preview_turns.rb`) | **Actively used** | Direct REST calls to Gemini, Groq, and local photo encoder; UTF-8 CSV parsing; HMAC digests. |
| **Python `3.12` + `onnxruntime==1.32.0` + `numpy==2.5.5` + `pillow==13.0.0`** | `PlugentBrain/docker/plugent-photo/Dockerfile` | Yes (`docker/plugent-photo/encoder.py`) | **Actively used (optional container)** | Local CLIP ViT-B/32 ONNX (`vision_model.onnx`, SHA-256 verified) behind stdlib `http.server.HTTPServer` on port `8090`. |
| **Vue `3.5.12`, Vue Router `4.4.5`, `vue-i18n` `9.14.5`, Vite `6.4.2`, Tailwind `3.4.19`, `axios` `1.20.0`** | `PlugentBrain/package.json` | Yes (`app/javascript/dashboard/routes/dashboard/plugent/*`) | **Actively used** | Owner Setup, Knowledge Intake, Catalogue, Details, CSV Import, and Test Chat SPA views. |
| **`devise`, `devise_token_auth`** | `PlugentBrain/Gemfile:88-91` | Indirectly (`BaseController` relies on `current_user`) | **Actively used** | Header-based dashboard user authentication (`access-token`/`client`/`uid` or Bearer). |
| **`ruby_llm` (`~> 2.1.1`), `ruby-openai`, `ai-agents` (`~> 0.14.0`)** | `PlugentBrain/Gemfile:204-207` | **NO** (0 references in Plugent) | **Unused / Redundant for Plugent** | Inherited upstream Chatwoot Captain gems. Plugent uses hand-rolled `Net::HTTP`. |
| **`pg_search`, `searchkick`, `opensearch-ruby`** | `PlugentBrain/Gemfile:75-76,173` | **NO** | **Unused by Plugent** | Inherited upstream; Plugent uses Arel `ILIKE '%...%'`. |
| **`cld3`, `iso-639`, `telephone_number`, `json_schemer`, `csv-safe`, `pundit`, `image_processing`, `rest-client`, `opentelemetry-sdk`, `opentelemetry-exporter-otlp`** | `PlugentBrain/Gemfile` | **NO** | **Unused by Plugent** | Installed upstream; Plugent hand-rolls regex language detection, BD phone regex, manual JSON validation, `ShopContext` authz, stdlib `csv`. |
| **`facebook-messenger`, `koala`, `twilio-ruby`, `shopify_api`, `stripe`, `google-cloud-dialogflow-v2`, `line-bot-api`, `slack-ruby-client`** | `PlugentBrain/Gemfile:108-216` | **NO** | **Unused by Plugent** | Upstream Chatwoot channel/billing gems; completely unwired from Plugent AI. |
| **`roo`, `caxlsx`, `httparty`, `mini_magick`** | **NOT installed** | No | Not present | Verified absent from `Gemfile`. |

---

## C. Repository Architecture

### Actual Verified Architecture (`VERIFIED IMPLEMENTATION`)

```mermaid
flowchart TD
    subgraph Browser["Owner / Staff Browser (Vue 3 SPA)"]
        UI_Setup["Setup.vue + KnowledgeIntake.vue"]
        UI_Cat["Catalogue.vue / CatalogueDetails.vue / CatalogueImport.vue"]
        UI_Chat["TestChat.vue (Admin only; local-only assistantEnabled toggle)"]
    end

    subgraph Rails["PlugentBrain Rails 8 API (Chatwoot CE Fork)"]
        Auth["BaseController: DeviseTokenAuth dashboard User only"]
        Ctx["Plugent::ShopContext (FOR UPDATE/SHARE + SET LOCAL plugent.account_id, plugent.actor_id)"]
        Ctrl_CRUD["Setup / Settings / Knowledge / Catalogue / Variants / Images / Imports Controllers"]
        Ctrl_Chat["TestChatController (create / show / destroy / usage)"]
        KDrafts["Plugent::KnowledgeDrafts (optional :drafts LLM call)"]
        ChatwootLive["Chatwoot Live Channels (FB / IG / WA / Web Widget) -> Message -> Sync/AsyncDispatchers"]
    end

    subgraph Workers["Sidekiq Workers"]
        Job_Turn["Plugent::PreviewTurnJob"]
        Job_Photo["Plugent::IndexCataloguePhotoJob"]
        Job_Trim["Plugent::TrimImportPreviewsJob (hourly :15 cron)"]
    end

    subgraph AI["Plugent::Assistant Pipeline (Inside Sidekiq)"]
        Policy["PreviewPolicy (assistant_enabled / model_written_replies / revision / kill switch)"]
        GR["GroundedReply (guards, regex Router, Interpreter, Retrieval, ReplyTemplates)"]
        PM["PhotoMatches + PhotoColourHint + PhotoWarmHue"]
        PR["ProviderRouter + ProviderCircuit (<=1 call, OFF by default)"]
    end

    subgraph Infra["Data Stores & External Services"]
        PG["PostgreSQL 16 + pgvector (public.* + 7 plugent.* tables with FORCE RLS)"]
        RedisMain["Primary Redis (Sidekiq + PreviewTurns + ConversationState + ReplyBudget)"]
        RedisPhoto["Volatile Photo Redis (no RDB/AOF, 5-min TTL, optional)"]
        Encoder["Local Python CLIP ViT-B/32 ONNX HTTPServer (:8090, optional)"]
        LLMs["Gemini API / Groq API (Net::HTTP, opt-in only)"]
    end

    UI_Setup --> Auth
    UI_Cat --> Auth
    UI_Chat --> Auth
    Auth --> Ctx
    Ctx --> Ctrl_CRUD
    Ctx --> Ctrl_Chat
    Ctrl_CRUD --> PG
    Ctrl_CRUD --> KDrafts
    Ctrl_CRUD -.->|enqueue on image upload| Job_Photo
    Ctrl_Chat --> RedisMain
    Ctrl_Chat -.->|if photo| RedisPhoto
    Ctrl_Chat -->|enqueue| Job_Turn
    UI_Chat -.->|poll every 500ms up to 90x| Ctrl_Chat

    Job_Turn --> Policy
    Job_Turn --> GR
    GR --> Ctx
    GR --> PG
    GR --> RedisMain
    GR -.->|if photo turn| PM
    PM --> RedisPhoto
    PM --> Encoder
    PM --> PG
    GR -.->|only if model_written_replies=true| PR
    KDrafts -.->|only if model_written_replies=true| PR
    PR -.->|Net::HTTP POST, 5s deadline| LLMs

    Job_Photo --> Ctx
    Job_Photo --> Encoder
    Job_Photo --> PG
    Job_Trim --> PG

    ChatwootLive --> PG
    ChatwootLive -.-x|"NO CONNECTION"| AI
```

### Actual vs. Documented / Proposed Architecture
- **SRS v1.3 (`DOCUMENTED REQUIREMENT`, `plan/Plugent Main SRS by Team Pointfex.md`):** Specifies an agentic AI sales assistant using a vision-capable LLM API with validated business-scoped tool calls, multi-turn conversation memory, live Meta channels (Facebook Messenger, Instagram, WhatsApp), unified inbox handoff with takeover timers and waiting queues, and COD order/booking creation with atomic stock decrement and bilingual receipts.
- **Early Design Blueprint (`PROPOSED DESIGN`, `plan/08-ai-voice-and-deployment.md`, `docs/AI_ENGINE_ARCHITECTURE_PLAN.md`):** Proposed Gemini multimodal text+image embeddings in `pgvector` (RAG), Gemini tool calling, optional Claude Haiku challenger, S3/Supabase object storage, and a future Twilio/Gemini Live phone voice gateway.
- **Actual Code (`VERIFIED IMPLEMENTATION`):** Deterministic regex router + hardcoded templates (`Router` / `Interpreter` / `GroundedReply`) + optional opt-in 1-call JSON classifier/slot-orderer (Gemini or Groq via raw `Net::HTTP`) + local Python CLIP ONNX visual matcher + Owner Test Chat only + PostgreSQL `bytea` catalogue images + zero live-channel wiring + zero orders/bookings/voice.

---

## D. Documentation Inventory

All **68 project-authored Markdown documents** across root, `PlugentBrain/`, `plan/`, `docs/`, and `docs/team/` (plus **17 JSON/JSONL evaluation datasets/logs** in `docs/` and **34 evidence/runner artifacts** in `plan/evidence/phase2-answer-quality/`) were discovered and read in full. Upstream vendored/dependency docs and Chatwoot Rails upgrade notes (`PlugentBrain/docs/`) are excluded from the main inventory.

### 1. Root & `PlugentBrain/` Documents (4 files)
1. **`README.md` (22 lines):** Repo entry point anchoring work to SRS v1.3, `docs/team/STATUS.md`, `ARCHITECTURE_OVERVIEW.md`, Gate 1 Go (`cbdff1f` from `f498779`), and starting new work from `dev`. **Status:** Current (though links into stale `plan/README.md`).
2. **`PlugentBrain/AGENTS.md` (127 lines):** Prepends Plugent task entry (L5–23: paths, RLS, holdout hygiene, local `docker/plugent-photo`) onto unmodified upstream Chatwoot developer rules (L25–127). **Status:** Partially outdated — inherited sections conflict with Plugent (L59–60 prohibit raw SQL & prefer model validations over DB constraints vs forced RLS/DB constraints; L103–108 mandate `enterprise/` overlays despite `enterprise/` being excluded; L110–112 require `config/llm.yml` & `Llm::FeatureRouter` vs Plugent's ENV adapters; L123 requires Linear PR tickets).
3. **`PlugentBrain/SOURCE-IMPORT.md` (15 lines):** Provenance of Chatwoot CE snapshot (`c9204f1e8481c1b4268f26751048e1e8c897b675`, 10,225 files, `enterprise/` and `spec/enterprise/` excluded). **Status:** Partially outdated — L15 falsely claims `plan/gate-1/README.md` still builds `v4.20.3`.
4. **`PlugentBrain/README.md` (139 lines):** Untouched upstream Chatwoot README promoting Captain AI (L39–41), `develop`/`master` git-flow (L98–99), and Heroku/DO deploys. **Status:** Outdated / unedited upstream artifact.

### 2. Core SRS & `plan/` Documents (32 Markdown files)
5. **`plan/Plugent Main SRS by Team Pointfex.md` (524 lines — read completely):** Working baseline **Version 1.3** (7 Dec 2026) updating Word SRS v1.2. Defines:
   - **AI/Agentic:** Agentic AI with validated business-scoped tools, no unrestricted DB access, no auto-dispatch (L64–73, FR-15, L482); multilingual Bangla/English/Banglish (FR-10); grounded lookup (FR-11); zero invention + handoff (FR-12, NFR-04); conversation memory (FR-14); bot disclosure (FR-16); smart discovery ≤5 items (FR-17); photo recognition (FR-18); SKU/name match (FR-19); honest no-match (FR-20); in-catalogue suggestions (FR-25); quotas/cost logs (FR-27, NFR-14); vision LLM API backend-only (IF-04); prompt-injection defense (NFR-09); swappable providers (NFR-16). Retires Virtual Try-On (`WON'T`: FR-21–24/26, IF-05, NFR-02).
   - **Multi-tenancy & Roles:** Native Account + PostgreSQL RLS + restricted DB role (FR-01, §3.3, IF-06/07, DATA-01, NFR-07); Owner & Staff roles only (FR-43, §12.3).
   - **Shop Setup & Catalogue:** 6 templates (FR-02), custom fields/variants/images/price/stock (FR-03), UTF-8 CSV (FR-04, IF-10), active knowledge only (FR-05, L255), no-code settings including language/tone/delivery/order fields/takeover/instructions (FR-07), preview Test Chat + on/off switch (FR-08), Price `> 0` and stock `>= 0` (§5.4 L254), exact decimal BDT (DATA-02).
   - **Channels & Handoff:** Messenger, Instagram, WhatsApp Cloud API (FR-06, FR-09, FR-13, FR-36, IF-01–03), handoff triggers (FR-39), timed 60m (P)/indefinite takeover (FR-40), waiting queue with SLA/window alerts (FR-41), conditional follow-ups (FR-44–47).
   - **Orders/Bookings/Receipts:** Explicit confirmation (FR-31), atomic order + stock decrement + idempotency (FR-32, NFR-05), bilingual receipts (FR-33, DATA-04), COD only (FR-34), `Pending → Confirmed → Shipped → Delivered / Cancelled` + `OrderStatusLog` (L261, L340–347), service bookings (`Requested → Confirmed → Completed | Cancelled`, L262). Courier/packing/online payment OUT of v1. Voice NOT mentioned anywhere.
   - **Security/NFRs:** CP-01–10, DATA-06 (30-day customer photo retention (P)), NFR-01 (<10s avg, ≥95% <30s), NFR-06 (99% uptime), NFR-08 (HTTPS/sigs/no leaks), NFR-10 (expiring links + 7-day deletion), NFR-13 (50 concurrent chats), NFR-15 (restore test), AC-01–11, TC-01–20.
   - **Status:** Current baseline DRAFT with internal gaps (§7.9 `Follow-up workflow` empty at L348–349; missing §10.2–10.4; missing `BL-01`/`BL-03`; §2.2 vs §8.2 `BL-02` tension; §12.2 open items) and major divergence from Phase 2 implementation.
6. **`plan/README.md` (55 lines):** Cleanup register (`C01`–`C09`), scope decisions, 4-phase summary, clone steps. **Status:** Outdated (`C01–C05` stale; points to `pramit/plugent-gate1-phase1-handoff` instead of `dev`; Gemini-only).
7. **`plan/team-workflow.md` (30 lines):** 4-track workflow (A/B/C/D), PR/review rules; records Gate 1 runner was unnamed (L3). **Status:** Partially outdated (stale handoff branch, Gemini-only).
8. **`plan/Plugent Deployment and MVP Acceptance Guide.md` (132 lines):** Route A (Oracle Always Free Ampere A1 ARM64 VM: 2 OCPUs / 12 GB RAM / 200 GB) and Route B (local PC + Cloudflare named HTTPS tunnel), Meta onboarding, two-shop AC-01–11 verification. **Status:** Partially outdated (omits `docker/plugent-photo`, volatile photo Redis, Groq, and `x86_64-linux-musl` gRPC pin risk on ARM64).
9. **`plan/01-foundation.md` (109 lines):** Phase 1 roadmap (`P1-01`–`P1-15`), Waves 0–3, release checklist. **Status:** Partially outdated (unchecked release boxes; `P1-01` L67 still cites `v4.20.3`).
10. **`plan/02-ai-product-discovery.md` (66 lines, EN/BN):** Phase 2 plan (`P2-01`–`P2-06` + T9/T10/T7/T4 follow-up). **Status:** Slightly lagging `dev` (stops at `0a289be`, omits Groq, local encoder specifics, frozen visual thresholds).
11. **`plan/03-meta-inbox-handoff.md` (51 lines, EN/BN):** Phase 3 planned Meta channels, same-process Rails bridge, dedup, serialized takeover, T8 attachment grouping. **Status:** Current planned work (unbuilt).
12. **`plan/04-orders-pilot.md` (51 lines, EN/BN):** Phase 4 planned COD orders, service bookings, atomic stock decrement, bilingual receipts (Instagram short-lived signed link), two-shop pilot, optional phone voice `V-02/03`. **Status:** Current planned work (unbuilt).
13. **`plan/05-source-code-review.md` (51 lines, EN/BN):** Historical read-only comparison of Chatwoot CE, Chatty, and FastAPI template. **Status:** Historical / Superseded.
14. **`plan/06-delivery-playbook.md` (50 lines, EN/BN):** Delivery rules, 4-track file ownership, 4-actor security matrix. **Status:** Partially outdated (cites stale team name `"Team Calcium"` and branch `phase-1/foundation` at L35).
15. **`plan/07-community-edition-independence.md` (45 lines, EN/BN):** CE exclusions, Hub removal, gates `CE-01`–`CE-05`. **Status:** Internally conflicting (L7 states Gate 1 egress passed; L45 states no installation/egress evidence collected yet; L20/L33 cite `v4.20.3`).
16. **`plan/08-ai-voice-and-deployment.md` (86 lines, EN/BN):** Early AI/RAG/Gemini multimodal embeddings/`pgvector`/Supabase PG+S3/Phone Voice (`V-01`–`V-03`, `DEP-04`) blueprint. **Status:** Superseded on AI/RAG/storage; Phone Voice is absent from SRS v1.3; cites `"Team Calcium"` (L74).
17. **`plan/09-requirements-traceability.md` (80 lines, EN/BN):** SRS v1.2→v1.3 scope changes + historical traceability. **Status:** Internally conflicting (L11 mandates RLS; L77 leaves DB RLS an "Open deviation").
18. **`plan/10-phase-1-system-design.md` (124 lines):** Detailed Phase 1 spec: RBAC, forced RLS, 9 entities, REST contract, PG `bytea` (L90) vs object store with no presigned URLs (L94), Bangla CSV, 20-shop capacity hypothesis (~38 GiB). **Status:** Current Phase 1 spec (L121 cites `v4.20.3`; single delivery fee at L58; price `>= 0` & `quote`/null at L66 conflicts with SRS L254).
19. **`plan/11-phase-1-design-review.md` (53 lines):** Independent adversarial review (`DR-01`–`DR-09`: 6 Blockers, 3 High) + SQLite/PGlite prototypes. **Status:** Historical checklist (L53 Gate 1 hold superseded while §7.4 A/B sign-off remains Pending).
20. **`plan/evidence/phase1-progress.md` (106 lines):** Orion's local Phase 1 build/test log (forced RLS on 7 tables, 8,562 RSpec, 5,569 Vitest, 5 Playwright, 19s restore). **Status:** Historical local log (predates Gate 1 Go and `dev` merge).
21. **`plan/gate-1/README.md` (67 lines) & `plan/gate-1/GO-NO-GO.md` (75 lines):** Gate 1 clean-run runbook & Dec 10 formal Go verdict from Linux Mint run at `f498779` (`cbdff1f`). **Status:** Current (runner unnamed at `GO-NO-GO.md:9` despite `README.md:65` requiring name).
22. **`plan/gate-1/API-DB-SIGNOFF.md` (50 lines):** Phase 1 API/DB contract & Word §7.4 auth sign-off sheet. **Status:** Outdated / Incomplete — all 4 track approvals (A/B/C/D) remain **Pending** (L45–48); L5/L50 still say Gate 1 is not Go and catalogue is future work.
23. **`plan/phase-2-acceptance/README.md` (79 lines) & `SIGNOFF.md` (26 lines):** Formal Phase 2 acceptance runbook (`preflight.py`, 120+120 caption-free visual gate ≥102 hits / ≤6 FA / 0 ineligible, Bangla review, 50-conv/100-turn Sidekiq load, restore & 7-day policy) and **PENDING** sign-off ledger (all 5 gates Unassigned/Pending). **Status:** Current (added in `HEAD` `c0e0ab8`).
24. **`plan/evidence/phase2-answer-quality/` (8 Markdown files):**
    - `README.md` (49 lines): Historical Part 0 snapshot (Gemini 503/timeout, Groq 6/7 vs local 7/7, flags unverified revocation of chat-exposed Gemini test key at L47). **Superseded** by `provider-layer.md` & `fresh-evaluation.md`.
    - `provider-layer.md` (62 lines): Current dual-provider Rails adapter spec (Gemini + Groq, 5s deadline, 1s fast 429/503 failover, 3-fail/30s circuit breaker; proves Groq's 8,000 TPM / 1,000 RPD ≈ 10–11 replies/min fails SRS NFR-13's 50 concurrent chats; documents Gemini/Groq retention & training terms). **Current**.
    - `fresh-evaluation.md` (108 lines): Current chronological log — v1 55 convs tied 34/55 (61.8%) local & Groq; freeze `92187e0` 55/55 local v2, 152/152 ordinary, reserved 48-case holdout **42/48**, inline-job 50-conv smoke, Alpine gRPC segfault → `x86_64-linux-musl` binary pin (`0a289be`/`9372c6a`). **Current**.
    - `fresh-misses.md` (69 lines): Historical v1 miss ledger (29 local / 34 Groq misses). **Historical**.
    - `fresh-samples.md` (203 lines): 25 raw fictional Bangla/Banglish/mixed reply pairs marked pending Bangla reviewer. **Pending review**.
    - `open-question-validation.md` (9 lines): Current spec of the constrained slot-based validator and explicit limits. **Current**.
    - `working-tree-audit.md` (67 lines): Historical Part 0 inventory of 49 uncommitted paths at `bcef23a`. **Superseded**.
    - `knowledge-intake-browser/README.md` (19 lines): 1440/360px Playwright walkthrough using a minimal isolated Vite shell & inline `PreviewTurnJob` (not full bundle or Sidekiq). **Current freeze evidence (bounded)**.

### 3. AI Engine & Team Docs (`docs/` and `docs/team/` — 31 Markdown files + 17 JSON/JSONL files)
25. **`docs/AI_ENGINE_ARCHITECTURE_PLAN.md` (172 lines):** Original Phase 2 AI blueprint (`gemini-3.1-flash-lite`, `claude-haiku-5-5` challenger, `gemini-embedding-2`, 6 tools, 8 stages). **Status:** Superseded & internally inconsistent (L18 patched for local photos; L58/75/159 still propose `gemini-embedding-2` & defer photos).
26. **`docs/P2-01_TEST_CHAT_CONTRACT.md` (55 lines):** Original text-only Test Chat contract (rejects attachments `422`, title-only FAQ, `"ward or city corporation"`). **Status:** Outdated & internally conflicting (L5/55 say P2-02 pending/no endpoint while L45–54 document completed P2-02).
27. **`docs/P2-01_EVAL_V2_MERGE.md` (54 lines):** Audit of merging Codex v1 + Claude seeds into `P2-01_TEST_CHAT_EVAL_V2.json` (152 eval + 36 holdout). **Historical**.
28. **`docs/P2-03_GROUNDED_REPLY_REVIEW.md` (81 lines) & `docs/P2-03_FOLLOWUP_REVIEW.md` (44 lines):** Early P2-03 runs (146→152/152, 100/100 paraphrases, 28/36 frozen holdout, 100-call live Gemini benchmark: 7 HTTP 200 / 81 HTTP 429 / 12 timeouts up to 11.27s; notes untracked `.env` held old leaked key at `GROUNDED_REPLY_REVIEW.md:79`). **Historical**.
29. **`docs/P2-03_MESSY_V2_SCORING.md` (80 lines) & `docs/P2-03_SAMPLE_REPLIES.md` (26 lines):** 60-case Messy v2 rubric (40 DEV + 20 LOCKED; mandates `"area or thana"` and M009 red-coat jacket offers) & early sample replies. **Historical / Superseded** (M058 pending & holdout unrun notes stale).
30. **`docs/team/ARCHITECTURE_OVERVIEW.md` (98 lines):** Canonical team architecture (modular monolith, 5 boundaries, T1 Interpreter, intake splitting, ≤1 model call, photo toggle, kill switch, deferred list). **Status:** Current canonical, except L59 contradicts implemented code by saying *"Defer a second provider until measured reliability justifies one."*
31. **`docs/team/STATUS.md` (48 lines):** Master status dashboard (Gate 1 Go, T1 local sign-off noting **145 RuboCop offenses** at L15, Parts 1–4, freeze `92187e0`, 42/48 reserved holdout, Dec 11 audit). **Status:** Current (L41 lags Dec 11 Gemini 200 smoke in `NAIM_LOCAL_PHASE2.md:27`).
32. **`docs/team/PHASE2_LOCAL_AUDIT.md` (97 lines):** Dec 11 engineering audit superseding `NAIM_LOCAL_PHASE2.md`: 7 bugs fixed (Redis metadata TTL, 90-poll wait, `/tmp` tmpfs, `Retry-After` throttling, caption-free scorer, strict 120+120 exit code, 8 ESLint errors → 0 errors / 38 warnings), 103 RSpec, 12 Vue, 7 Node, 50-conv/100-turn Sidekiq load (mean 1,866 ms, p95 2,619 ms), local backup/restore, and 4 open acceptance gates. **Status:** Current (most rigorous local evidence).
33. **`docs/team/OPEN_ISSUES.md` (81 lines):** Release blockers (Phase 1 contracts, 120+120 photos, Bangla review, Gemini/Groq quotas/privacy, exposed key rotation, inherited Chatwoot fixture provenance at L66, exact stock exposure policy at L67, holdout exhaustion at L68) + T1–T10 tables. **Status:** Current on blockers, **Outdated** on T2–T10 tables & L50 misses (already implemented in `92187e0`) and omits 145 RuboCop offenses.
34. **`docs/team/HOW_TO_RUN.md` (121 lines):** Local setup, 152-case review, prod Docker build, teammate acceptance checks (`verify-preview.cjs`). **Status:** Current (omits Groq env vars at L5 and 4 GiB `NODE_OPTIONS` heap arg at L63–65).
35. **`docs/team/P2_PHOTO_LOCAL_RUN.md` (38 lines) & `P2_PHOTO_STAGING_RESTORE.md` (66 lines):** Local CLIP encoder runbook (documents manual `GRANT UPDATE` SQL for `gate1_runtime` at L11–14!) & Dec 10 staging deletion/restore rehearsal (caught filename log leak fixed in `dd3a39b`). **Status:** Current.
36. **`docs/team/DECISIONS.md` (15 lines), `GLOSSARY.md` (11 lines), `M058_SAFETY.md` (9 lines), `HANDOFF_REGRESSION.md` (21 lines):** Decision log (9 rows; missing CLIP switch entry), glossary, Orion's Dec 9 M058 999 approval, 21-prompt handoff regression. **Status:** Current / Historical passing evidence.
37. **Lagging / Historical `docs/team/` logs (11 files):** `CHANGELOG.md` (stops at Dec 10 `0a289be`), `ROLE_HANDOFFS.md` (stale — still tells Track C to build T1 and Track D to curate 30–50 convs), `TEST_CHAT.md` (text-only Dec 9 unminified Vite snapshot), `GEMINI_LIMITS.md` (Dec 9 snapshot), `NAIM_LOCAL_PHASE2.md` (explicitly superseded by `PHASE2_LOCAL_AUDIT.md:13`), `P2-04_PHOTO_PLAN.md` (pre-implementation design), `P2_PHOTO_ACCEPTANCE.md` (scrambled chronology + stale 4/8 failure text at L167 contradicting L12–20), `P2_RUN2_VERIFICATION.md` (reverted `E16` red coat to `no_match` at L43), `MESSY_REVIEW.md`, `MESSY_V2_{DEV,FREEZE,LOCKED}.md` (LOCKED scored 7/20 = 33.3% equal-weight, **0/5 Bangla**), `WORDING_SAMPLES.md`.
38. **Non-Markdown datasets/logs in `docs/` (17 files):** `P2-01_TEST_CHAT_EVAL_V1.json` (136 cases), `P2-01_TEST_CHAT_EVAL_V2.json` (152 eval + 36 holdout), `P2-03_FRESH_HOLDOUT_V2.json` (48 cases — metadata stale: still says `"status": "reserved_unrun"` despite running 42/48), plus 14 `.jsonl` evaluation/latency/messy result logs.

### Complete Contradictions Matrix Across `docs/` & `plan/`
| # | Topic | Conflicting Sources & Exact Lines | Forensic Assessment |
|---|---|---|---|
| **C1** | **Photo embeddings: Gemini vs Local CLIP ONNX** | `docs/AI_ENGINE_ARCHITECTURE_PLAN.md:58,75,159` & `plan/08-ai-voice-and-deployment.md:28` propose Gemini multimodal embeddings; `docs/team/P2-04_PHOTO_PLAN.md:7,18-23` & `P2_PHOTO_LOCAL_RUN.md:3` use local CLIP ViT-B/32 ONNX ("Photos are never sent to Gemini"). | Local CLIP ONNX is implemented; `AI_ENGINE_ARCHITECTURE_PLAN.md` is internally inconsistent with its own L18 patch. |
| **C2** | **LLM providers: Gemini-only vs Gemini + Groq** | SRS, `plan/README.md:15`, `02-ai-product-discovery.md:7,19`, `docs/team/ARCHITECTURE_OVERVIEW.md:59` ("defer second provider"), `HOW_TO_RUN.md:5` omit Groq; `plan/evidence/phase2-answer-quality/provider-layer.md:7-17` & `docs/team/STATUS.md:23` document implemented Gemini + Groq routing. | Both `Gemini` and `Groq` adapters exist in code; Claude challenger (`AI_ENGINE_ARCHITECTURE_PLAN.md:58`) was never built. |
| **C3** | **Live Gemini smoke status** | `docs/team/STATUS.md:21,23,27,41` & `OPEN_ISSUES.md:50,54` report HTTP 400/503/timeouts; `docs/team/NAIM_LOCAL_PHASE2.md:26-27` (Dec 11) reports HTTP 200 validated structured output (3,169 ms). | `STATUS.md:41` lags Dec 11 smoke; paid quota/billing/privacy/rotation remain unverified across all docs. |
| **C4** | **Gate 1 & P2-02 status (internal & external)** | `docs/P2-01_TEST_CHAT_CONTRACT.md:5,55` says Gate 1 deferred & P2-02 pending / no Test Chat endpoint while L45–54 of the same file logs completed P2-02; `plan/gate-1/API-DB-SIGNOFF.md:5,45-50` says Gate 1 not yet Go and all 4 tracks Pending; `GO-NO-GO.md:5-9` declares Go with an unnamed runner despite `gate-1/README.md:65` requiring the runner's name. | Stale sign-off/contract headers; formal A/B/C/D Phase 1 sign-offs remain Pending. |
| **C5** | **Test Chat attachments & production bundle** | `docs/P2-01_TEST_CHAT_CONTRACT.md:9,17` mandates rejecting attachments (`422`); `docs/team/TEST_CHAT.md:1-21` describes text-only unminified Vite. `P2_PHOTO_LOCAL_RUN.md:3,20,22` & `PHASE2_LOCAL_AUDIT.md:25,46` confirm multipart photo uploads & minified Docker builds. | `P2-01_TEST_CHAT_CONTRACT.md` & `TEST_CHAT.md` are outdated. |
| **C6** | **Ticket T1–T10 completion lag** | `docs/team/ROLE_HANDOFFS.md:9-10` still assigns Track C to build T1 and Track D to curate 30–50 convs; `OPEN_ISSUES.md:26-42,50` lists T2–T10 as pending. `STATUS.md:7-31` & `CHANGELOG.md:253-265` confirm T1–T10 work was implemented in Parts 1–4 & `92187e0`. | `ROLE_HANDOFFS.md` and `OPEN_ISSUES.md` ticket tables were not updated. |
| **C7** | **Red-coat ("find red coat") expected output** | `docs/P2-01_TEST_CHAT_EVAL_V2.json` (`E16-*`) & `P2_RUN2_VERIFICATION.md:43` require `no_match`; `P2-03_MESSY_V2_SCORING.md:21` (`M009`) & `WORDING_SAMPLES.md:15-17` require offering jacket alternatives. | Unresolved behavioral contradiction between frozen v2 ordinary eval and Messy v2. |
| **C8** | **Uncertain delivery zone wording** | `docs/P2-01_TEST_CHAT_CONTRACT.md:16,29` requires `"ward or city corporation"`; `P2-03_MESSY_V2_SCORING.md:24-25` explicitly forbids `"city corporation"` and mandates `"area or thana"`. | Code implements `"area or thana"`; `P2-01` contract stale. |
| **C9** | **M058 gas-emergency approval** | `P2-03_MESSY_V2_SCORING.md:1,70,74-80` says M058 pending approval / disabled; `docs/team/M058_SAFETY.md:3` & `STATUS.md:43` confirm Orion's Dec 9 approval and live Test Chat route. | Historical freeze docs superseded. |
| **C10** | **Reserved 48-case holdout (`P2-03_FRESH_HOLDOUT_V2.json`)** | File metadata still says `"status": "reserved_unrun"`; `STATUS.md:31` & `OPEN_ISSUES.md:68` confirm it ran once (`42/48`) and misses were patched in `0a289be`. | Both text holdouts (36-case & 48-case) are spent; zero unrun text holdouts remain in `docs/`. |
| **C11** | **Knowledge search: title-only vs body** | `P2-01_TEST_CHAT_CONTRACT.md:49` & `OPEN_ISSUES.md:30,50` describe title-only / pending body search; `CHANGELOG.md:260` & code (`retrieval.rb:202-215`) search title, body, and aliases. | Contract and `OPEN_ISSUES.md` lag code. |
| **C12** | **Catalogue price invariant (`> 0` vs `>= 0`/null)** | SRS §5.4 L254 mandates `Price above 0`; `plan/10-phase-1-system-design.md:66`, `API-DB-SIGNOFF.md:19`, and code (`catalogue_schema_v1.rb:51`) allow `0.00` BDT and `quote`/`null`. | Code follows Phase 1 system design, contradicting SRS L254. |
| **C13** | **Private photo storage & retention** | SRS `DATA-06` (30-day customer photo retention) & `NFR-10` (expiring links) vs `10-phase-1-system-design.md:90,94` (PG `bytea` table; no presigned URLs) vs `phase-2-acceptance/README.md:33,74` (volatile RAM / disabled persistence + 7-day policy). | Code uses PG `bytea` for catalogue photos and volatile 5-min Redis for buyer preview photos. |
| **C14** | **Upstream pin (`v4.20.3` vs `c9204f1e`) & `SOURCE-IMPORT.md`** | `PlugentBrain/SOURCE-IMPORT.md:15` claims `plan/gate-1/README.md` still uses `v4.20.3` (`bd8fd880`), contradicting `plan/gate-1/README.md:5,41,58`; `01-foundation.md:67` & `10-phase-1-system-design.md:121` still cite `v4.20.3`. | Checked-in `PlugentBrain` is based on `c9204f1e`. |
| **C15** | **Inherited `PlugentBrain/AGENTS.md` & `README.md` rules** | `AGENTS.md:59-60,103-112,123` prohibits raw SQL/DB constraints, mandates `enterprise/`, `config/llm.yml`/`Llm::FeatureRouter`, and Linear tickets; `PlugentBrain/README.md` promotes Captain AI. | Unscrubbed upstream Chatwoot copy clashing with Plugent architecture. |
| **C16** | **ARM64 Oracle deploy vs `x86_64-linux-musl` gRPC & Docker heap args** | `Deployment Guide:60-73` targets Oracle Ampere A1 ARM64; `fresh-evaluation.md:105,108` pinned `x86_64-linux-musl` gRPC 1.86.0. `P2_PHOTO_ACCEPTANCE.md:146,150` requires 4 GiB `NODE_OPTIONS` heap while `HOW_TO_RUN.md:63-65` omits it. | Build/arch portability risk on ARM64 and constrained build hosts. |
| **C17** | **Internal doc inconsistencies & stale metadata** | `07-community-edition-independence.md` L7 vs L45; `09-requirements-traceability.md` L11 vs L77; `P2_PHOTO_ACCEPTANCE.md` scrambled order & stale L167 4/8 failure text; `06-delivery-playbook.md:35` & `08-ai-voice-and-deployment.md:74` cite stale `"Team Calcium"`; FX rate `৳124.61` (`AI_ENGINE_ARCHITECTURE_PLAN.md:64`) vs `৳125` (`grounded_reply.rb:79`). | Documentation drift requiring consolidation. |

### Non-Markdown Evaluation Datasets & Logs Inventory (`docs/`, 17 files)
- `P2-01_TEST_CHAT_EVAL_V1.json` (136 cases, superseded), `P2-01_TEST_CHAT_EVAL_V2.json` (152 eval + 36 fashion-only holdout), `P2-03_FRESH_HOLDOUT_V2.json` (48 cases, stale `"reserved_unrun"` metadata), `P2-03_HOLDOUT_RESULTS.jsonl` (36 rows: 28/36), `P2-03_REVIEW_RESULTS.jsonl` (152 rows: 146/152), `P2-03_REVIEW_RESULTS_R2.jsonl` (152 rows: 152/152), `P2-03_PARAPHRASES.jsonl` & `P2-03_PARAPHRASE_RESULTS.jsonl` (100 rows: 100/100), `P2-03_REVIEW_ADDITIONS.jsonl` (12 phone/abuse cases), `P2-03_LATENCY_RESULTS.jsonl` (100 Gemini calls: 7×200 / 81×429 / 12 timeouts), `P2-03_THROTTLED_LATENCY.jsonl` (6 paced calls: 4×200 / 2 timeouts), `P2-03_MESSY_REVIEW.jsonl` / `MESSY_RESULTS.jsonl` / `MESSY_REPLAY.jsonl` (30 messy cases: 25→30/30), `P2-03_MESSY_V2.jsonl` (60 cases: 40 DEV + 20 LOCKED), `P2-03_MESSY_V2_DEV_RESULTS.jsonl` (39 scored: 10→33 full), `P2-03_MESSY_V2_LOCKED_RESULTS.jsonl` (20 rows: 7 full / 5 partial / 8 fail; 0/5 Bangla).

---

## E. Documentation vs. Implementation

| Feature / Decision | Document source | What the document says | What the code actually does | Status |
|---|---|---|---|---|
| **Agentic AI & tool calling** | `Plugent Main SRS` L64–73, FR-15, IF-04; `08-ai-voice-and-deployment.md` L28–31 | Vision-capable agentic LLM invoking validated business-scoped tools. | Deterministic regex `Router` + `Interpreter` + `GroundedReply` templates; LLM OFF by default; max 1 non-tool structured JSON call (5-enum intent or `{{F1}}` slot ordering) when opted in. | **IMPLEMENTED DIFFERENTLY** |
| **Multilingual Bangla / Banglish / English** | `Plugent Main SRS` FR-10 | Natural multilingual support matching customer language. | Regex detector (`router.rb:81-87`) selects 1 of 4 template tables (`bn`/`banglish`/`en`/`mixed`); hardcoded 5 categories & 5 colors; brittle outside eval phrasing. | **PARTIALLY IMPLEMENTED** |
| **Conversation memory** | `Plugent Main SRS` FR-14; `02-ai-product-discovery.md` | Remembers multi-turn conversation context. | Redis stores ONLY last single `item_id[:variant_id]`, 1 `area`, 1 `pair`, `zone_question`, `waiting_for_human` (`conversation_state.rb:36-67`). Zero transcript history; never sent to LLM. | **PARTIALLY IMPLEMENTED** |
| **Text RAG / `pgvector` knowledge retrieval** | `08-ai-voice-and-deployment.md` L13, L28 | `pgvector` RAG over business knowledge & glossary. | Zero text embeddings or vector search for knowledge/catalogue text. Uses SQL `ILIKE` title match then all-word AND across title/body/aliases (aborts if >8 words or >1 match; `retrieval.rb:193-240`). | **DOCUMENTED BUT NOT IMPLEMENTED** |
| **Photo product matching** | `Plugent Main SRS` FR-18; `AI_ENGINE_ARCHITECTURE_PLAN.md` L58; `P2-04_PHOTO_PLAN.md` | SRS: vision LLM; Plan v1: `gemini-embedding-2`; P2-04: local CLIP ONNX + `pgvector`. | Local Python CLIP ViT-B/32 ONNX (`encoder.py`) + `pgvector` cosine search (`PhotoMatches`) + libvips warm-hue veto. Independent 120+120 visual gate unrun; `phase1-runtime.sql:12` missing `UPDATE` breaks indexing under `gate1_runtime`. | **IMPLEMENTED DIFFERENTLY** (vs SRS) / **PARTIALLY IMPLEMENTED** (vs P2-04) |
| **Shop instructions, tone & default language** | `Plugent Main SRS` FR-07; `10-phase-1-system-design.md` L58 | Owner configures language, tone, delivery fees, AI instructions. | Saved in `plugent.business_settings` via `SettingsController` & `Setup.vue`, **but `instructions`, `tone`, and `language` are NEVER read by any AI service or sent to the LLM**. | **PARTIALLY IMPLEMENTED** (CRUD only) |
| **Product descriptions & custom attributes** | `Plugent Main SRS` FR-03, FR-11; `Templates` `sample_reply` | Store descriptions & template fields (`material`, `ram_gb`, `warranty_months`, `allergens`, etc.) and answer from catalogue. | Stored in DB, **never loaded by `Retrieval#catalogue_facts`** (`retrieval.rb:178-188`). Asking `material`/`leather`/`durability` hits hardcoded `:unknown_attribute` refusal (`grounded_reply.rb:722`). | **PARTIALLY IMPLEMENTED** (CRUD only) |
| **Dual LLM providers (Gemini + Groq)** | `ARCHITECTURE_OVERVIEW.md` L59 ("defer second provider"); `provider-layer.md` L7–17 | Conflicting docs (Gemini-only vs Gemini+Groq). | Both `Gemini` (`gemini-3.1-flash-lite`) and `Groq` (`openai/gpt-oss-20b`) implemented behind `ProviderRouter` + `ProviderCircuit`. | **CONFLICTING DOCUMENTATION** / **IMPLEMENTED AND VERIFIED** (code) |
| **Owner Test Chat & Assistant On/Off Switch** | `Plugent Main SRS` FR-08; `P2-01_TEST_CHAT_CONTRACT.md` | Preview chat creating no real orders + on/off switch. | Async Redis/Sidekiq preview works end-to-end with photo cards & source refs; backend `assistant_enabled` exists in `SettingsController`, **but `TestChat.vue:29,311-317` checkbox is local-only `ref(true)` and never reads/writes DB settings**. | **PARTIALLY IMPLEMENTED** |
| **Delivery fee calculation** | `Plugent Main SRS` §12.2; `P2-01_TEST_CHAT_CONTRACT.md` L22–31 | Flat fee or inside/outside Dhaka fees; clarify peri-urban areas. | Flat + inside/outside columns exist, **but zone matching is hardcoded to a 10-entry pilot JSON** (`plugent_delivery_zones.json`) requiring qualified names (`Banani DNCC`) and failing on `"Dhakar baire"`, `"Mirpur"`, `"Uttara"`, `"Sylhet"`. | **PARTIALLY IMPLEMENTED** |
| **Meta channels (Facebook, Instagram, WhatsApp)** | `Plugent Main SRS` FR-06, FR-09, FR-36, IF-01–03; `03-meta-inbox-handoff.md` | Connect official Meta channels and process customer chats via Plugent AI. | Upstream Chatwoot webhooks/builders exist in `PlugentBrain/`, **but ZERO live channel paths call any Plugent code**. | **DOCUMENTED BUT NOT IMPLEMENTED** |
| **Human handoff, takeover timer & waiting queue** | `Plugent Main SRS` FR-39–41; `03-meta-inbox-handoff.md` | Handoff triggers, timed/indefinite takeover, waiting queue UI with SLA alerts. | Test Chat sets Redis `waiting_for_human`, suppresses preview turns, renders `TestChatHandoff.vue`. **No live inbox takeover timer, no staff notification, no waiting queue, no return-to-AI.** | **PARTIALLY IMPLEMENTED** |
| **Orders, bookings, receipts, atomic stock decrement** | `Plugent Main SRS` FR-28–35, DATA-03/04; `04-orders-pilot.md` | Collect order fields, explicit confirmation, atomic stock decrement, status log, bilingual receipts. | **Zero order/booking/receipt tables, models, controllers, or services exist.** `order_status` routes to handoff; `order_lookup` routes to decline. | **DOCUMENTED BUT NOT IMPLEMENTED** |
| **Multi-tenant PostgreSQL RLS & restricted role** | `Plugent Main SRS` FR-01, NFR-07; `10-phase-1-system-design.md` L46–48 | Forced RLS on all Plugent tables + `NOBYPASSRLS` runtime role. | All 7 `plugent.*` tables have `ENABLE` + `FORCE RLS` (`plugent.account_id` + `plugent.actor_id`). **However:** default `docker-compose*.yaml` connects as `postgres` superuser (bypassing RLS), `phase1-runtime.sql` omits `UPDATE` on `catalogue_images`, and 0 RSpec tests verify RLS. | **PARTIALLY IMPLEMENTED** |
| **Fresh DB migrations & schema dumper** | `PlugentBrain/AGENTS.md` L62 | Reproducible Rails migrations & schema loads. | `20261209094730_add_plugent_delivery_zone_fees.rb` duplicates columns already in `setup_schema_v1.rb` (crashes fresh `db:migrate`); `schema_dumper.rb` omits 4 of 9 helpers. | **IMPLEMENTED DIFFERENTLY** (defective) |
| **Bangla CSV import** | `Plugent Main SRS` FR-04, IF-10; `10-phase-1-system-design.md` L96–101 | UTF-8 BOM templates, Bangla digits, preview/confirm, image flags. | Implemented (`CatalogueCsv`, `CatalogueImport`, `CatalogueImportsController`, `CatalogueImport.vue`). Any non-blank `image_reference` rejected (`image_not_supported`); archived SKUs permanently collide. | **IMPLEMENTED AND VERIFIED** (code read; 0 RSpec) |
| **Owner knowledge intake (paste/split/screen/approve)** | `02-ai-product-discovery.md` T9/T10; `ARCHITECTURE_OVERVIEW.md` L39–41 | Split notes, screen private info pre-LLM, manual approval, dated offers. | Implemented (`KnowledgeText`, `KnowledgeDrafts`, `KnowledgeController#suggestions`, `KnowledgeIntake.vue`). Over-aggressive `save_entry!` auto-hides public `address`/`cost` FAQs and rejects `offer`/`discount` policies lacking `expires_at`. | **IMPLEMENTED AND VERIFIED** (with defects) |
| **Chatwoot CE independence / Hub removal** | `07-community-edition-independence.md` `CE-01`–`CE-05` | Omit `enterprise/`, remove Hub pings/version checks/Gravatar/branding egress. | `enterprise/` absent; `ChatwootHub`, `CheckNewVersionsJob`, `TriggerDailyScheduledItemsJob`, `OnboardingController`, `PushNotificationService` stripped; `PLUGENT_DISABLE_HOSTED_SERVICES` guards added. Residual non-functional Captain CE controller/Vue scaffolding remains. | **IMPLEMENTED AND VERIFIED** |
| **Phone Voice Agent (`V-01`–`V-03`)** | `08-ai-voice-and-deployment.md` L39–50 (absent from SRS) | Optional Twilio/SIP + Gemini Live voice gateway. | Zero code exists. | **DOCUMENTED BUT NOT IMPLEMENTED** |
| **Virtual Try-On (FR-21–24, FR-26)** | `Plugent Main SRS` §2.2 / §4.3 (`WON'T`) | Retired/dropped in SRS v1.3. | Zero code exists. | **OUTDATED DOCUMENTATION** (retired) |
| **Phase 2 Independent Acceptance Gates** | `plan/phase-2-acceptance/README.md` & `SIGNOFF.md` | 120+120 caption-free photos, Bangla reviewer, target-host 50-conv Sidekiq load, restore, provider sign-off. | `SIGNOFF.md` is 100% **PENDING** across all 5 gates; no independent photo set in repo. | **UNVERIFIABLE** / **PENDING** |

---

## F. Actual Customer Message Lifecycle

### Part A — Manual Owner Test Chat (17-Step Exact Execution Trace)

1. **Frontend submission:** `PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/TestChat.vue:94-130` (`send()`) verifies local-only `assistantEnabled.value`, `isAdmin.value`, and non-empty `text` or `photo`. Generates UUID `requestId` (`crypto.randomUUID()`, reused if retrying the exact same message+photo) and sends JSON `{ request_id, preview_session_id, text }` or `FormData` (if `photo` attached) via `createWorkspaceRecord(shop, 'test_chat/turns', body, { signal })` (`workspaceApi.js`).
2. **API request:** `POST /api/v1/accounts/:account_id/plugent/test_chat/turns` (`config/routes.rb:60`) → `Api::V1::Accounts::Plugent::TestChatController#create` (`test_chat_controller.rb:4-21`).
3. **Authentication & authorization:** `BaseController#require_dashboard_user` (`base_controller.rb:20-24`) skips API/bot token filters and requires `!authenticate_by_access_token? && current_user.is_a?(User)` (DeviseTokenAuth dashboard headers). `preview_store` and `current_policy` invoke `with_shop` (`owner: true, write: false`) → `Plugent::ShopContext.with` (`shop_context.rb:8-41`), locking active `accounts` (`FOR SHARE`) and `account_users` (`FOR SHARE`), requiring `membership.administrator?` (`role == 1`). *(Because `write: false`, `marked_for_deletion_at` is NOT checked.)*
4. **Shop identification:** `params[:account_id]` validated via `ShopContext.resolve_account`; transaction-local GUCs `plugent.account_id` and `plugent.actor_id` are set via `set_config(..., true)` (`shop_context.rb:15-16,43-47`).
5. **Customer / preview identity:** No `Contact` record exists. `PreviewTurnJob` passes `customer_key: "preview-owner:#{actor_id}"` (`preview_turn_job.rb:23`).
6. **Conversation identification:** `PreviewTurns#create` (`preview_turns.rb:38-45`) verifies signed `preview_session_id` (`Rails.application.message_verifier('plugent_test_chat')`, checking `[account_id, actor_id, session_key]`, 30-min TTL) or creates a new UUID `session_key`. Worker constructs `conversation_key = "preview:#{row.fetch(:session_key)}"` (`preview_turn_job.rb:13`).
7. **Message persistence:** **Nothing is saved to PostgreSQL.** `PreviewTurns#create` (`preview_turns.rb:43-62`) writes turn JSON to primary Redis at `plugent:test_chat:<account_id>:<actor_id>:<request_id>` with `NX` and `EX` (30 min text / 5 min photo). If a photo is attached, `CatalogueImageBytes.from_upload` (`catalogue_image_bytes.rb:10-29`) strips EXIF and re-encodes to WebP (≤5 MiB, ≤12 MP), and `PreviewPhotoPayloads#set` (`preview_photo_payloads.rb:9-20`) stores Base64 bytes + caption in the separate volatile Redis (`PLUGENT_PREVIEW_PHOTO_REDIS_URL`, failing closed with `503` if unconfigured, same host/port as queue Redis, or RDB/AOF enabled). Controller enqueues `Plugent::PreviewTurnJob.perform_later(account_id, current_user.id, turn_id)` and responds `202 Accepted`.
8. **Conversation state retrieval:** `PreviewTurnJob#perform` (`preview_turn_job.rb:7-36`) claims the turn atomically via Lua `CLAIM` (`preview_turns.rb:8-18`, flipping `queued → running` and wiping `text`/`photo` from Redis), pops the ephemeral photo via `GETDEL` (`take_photo`), checks `PreviewPolicy` (`preview_policy.rb:23-28`), and calls `GroundedReply#call` (`grounded_reply.rb:111-213`) with `model_replies: policy.model_enabled? && !row[:photo], tailored_replies: true, open_questions: !row[:photo]`. `GroundedReply` checks `waiting_reason` in Redis (`conversation_state.rb:45-47`), runs deterministic `guard(...)` (`grounded_reply.rb:675-704`: gas emergency, human request, 5/min `ReplyBudget#rate`, payment proof, `HANDOFF`, `INJECTION`, `ABUSE`, `AI_QUESTION`, `PHONE_QUERY`), and loads `remembered_context` from Redis (`:item`, `:area`, `:pair`, `zone_question`; `conversation_state.rb:58-67`).
9. **Business context retrieval:** `GroundedReply#call` reads ONLY `account.name` (`shop_name`, `grounded_reply.rb:114`) for first-turn AI disclosure. `Retrieval#delivery_facts` (`retrieval.rb:242-248`) reads ONLY the 3 numeric delivery fee columns from `plugent.business_settings`. `instructions`, `tone`, `language`, and `setup_profiles` are **never loaded**.
10. **Product and knowledge retrieval:**
    - *Photo turns:* Executes the yield block → `PhotoMatches#call` (`photo_matches.rb:40-62`): tries exact SKU in caption first; otherwise reserves 1 daily attempt in `ReplyBudget#reserve_photo`, calls `PhotoEncoder#query` (`POST /embed/query` on Python CLIP service, up to 10 crops; retries `/embed/query/balanced` if empty), runs `Plugent::CatalogueImage.nearest_neighbors(:photo_embedding, vector, distance: 'cosine')`, filters by similarity (`>= 0.77`, or `>= 0.67` with matching caption colour), `CLOSE_GAP = 0.04`, and `PhotoWarmHue.conflict?`, returning ≤3 candidate cards. **Bypasses all text routing and LLM.**
    - *Text turns:* `Interpreter.call` (`interpreter.rb:74-78`) invokes regex `Router#call` (`router.rb:89-165`), validated by `Interpreter.valid_actions?`. `GroundedReply` then calls `Retrieval#call` (`retrieval.rb:15-31`), `Retrieval#sales` (`retrieval.rb:33-45`), or `Retrieval#offer` (`retrieval.rb:47-60`).
11. **Prompt construction:** Runs ONLY if `model_replies == true` (OFF by default) AND either (a) `lookup` returned `nil` → `:interpret` mode sending `{ language, facts: { text: message } }`, OR (b) Rails already selected/rendered verified fact strings `segments` → `:tailored` mode via `TailoredReply#request` (`tailored_reply.rb:64-66`) sending `{ question, focus, facts: { "F1" => "<rendered template>", ... }, allowed_frames, general_advice }` (or `:compose` if `tailored_replies` is false).
12. **LLM request:** `GroundedReply#generate` (`grounded_reply.rb:545-567`) enforces `call_count == 0`, JSON size `<= 3000` bytes, reserves daily micro-BDT spend in Redis (`ReplyBudget#reserve`), and calls `ProviderRouter#call` (`provider_router.rb:34-53`) → `Gemini` or `Groq` (`ProviderAdapter`, `Net::HTTP`, 5s absolute deadline, 0 retries, fast 429/503 failover within 1s).
13. **LLM response processing:** In `:interpret`, `ModelContract.interpret` validates `{ "intent": ..., "topic": ... }`, checks `KnowledgeTopics.matches_topic?`, re-validates via `Interpreter.valid_actions?`, and runs `resolve(route, language)`. In `:tailored`, `TailoredReply#render` (`tailored_reply.rb:68-166`) enforces exact keys `["clauses", "sources"]`, every `{{Fn}}` slot used once, opener in hardcoded `FRAMES` (no repeats), optional advice in hardcoded `ADVICE`, length `<= 650`, `<= 1` question mark, and exact numeric equality via `ClaimNumbers.call`. Then `GroundedReply` **re-runs `resolve(route, language)`** (`grounded_reply.rb:626`); if any DB fact changed during the LLM call, it discards the model output and restarts with refreshed facts.
14. **Backend operations / tool calls:** **NONE.** Zero tool loop, zero DB writes, zero order/booking mutations.
15. **Final response generation:** `GroundedReply#complete` (`grounded_reply.rb:858-894`) atomically updates Redis `ConversationState#apply` (`waiting_reason` if `would_handoff`, single `item[:variant]`, `pair`, `area`, `disclosed`), localizes digits to Bengali if `local_digits`, enforces sentence punctuation (`।`), appends `ReplyTemplates.next_step` (when `!open_questions`), prepends one-time AI disclosure (`"Ami <Shop>-er AI assistant."`), and logs sanitized JSON event `plugent_assistant_run`.
16. **Response persistence:** `PreviewTurnJob#perform` (`preview_turn_job.rb:35-36,48-51`) re-loads `PreviewPolicy` and applies `policy.present(...)` (suppressing if disabled, revision changed, or `waiting_for_human`), then stores the completed JSON payload in primary Redis via Lua `COMPLETE` (`KEEPTTL`, `preview_turns.rb:19-23,76-79`). Never written to PostgreSQL.
17. **Frontend polling & delivery:** `previewPolling.js:1-24` polls `GET /api/v1/accounts/:account_id/plugent/test_chat/turns/:id` every `500 ms` up to `90` times (`45 s`). `TestChatController#show` (`test_chat_controller.rb:23-32`) re-runs `current_policy.present(...)` and live-refreshes any photo `cards` via `PhotoMatches#refresh` before responding. `TestChat.vue` renders the turn, `TestChatHandoff`, `PhotoMatchCard`, expandable `sources`, and refreshes `GET test_chat/usage`.

### Part B — Real Customer Messaging Channels (`VERIFIED IMPLEMENTATION`)
Exhaustive `git grep` across `PlugentBrain/app/`, `lib/`, and `config/` confirms **ZERO live customer channels call any `Plugent::*` service or job**:
- **Facebook Messenger:** `Integrations::Facebook::WebhookServer` (`config/routes.rb:772`) → `config/initializers/facebook_messenger.rb:53-75` → `Webhooks::FacebookEventsJob` (`app/jobs/webhooks/facebook_events_job.rb:5-16`) → `Integrations::Facebook::MessageCreator#perform` (`lib/integrations/facebook/message_creator.rb:10-44`) → `Messages::Facebook::MessageBuilder#perform` (`app/builders/messages/facebook/message_builder.rb:20-53`) → `conversation.messages.create!`. **Plugent AI NOT called.**
- **Instagram (Direct Login & Messenger):** `Webhooks::InstagramController#events` (`app/controllers/webhooks/instagram_controller.rb:6-24`) → `Webhooks::InstagramEventsJob` (`app/jobs/webhooks/instagram_events_job.rb:16-151`) → `Instagram::MessageText` / `Instagram::Messenger::MessageText` → `Messages::Instagram::BaseMessageBuilder#build_message` (`app/builders/messages/instagram/base_message_builder.rb:94-109`) → `conversation.messages.create!`. **Plugent AI NOT called.**
- **WhatsApp (Cloud API & 360Dialog):** `Webhooks::WhatsappController#process_payload` (`app/controllers/webhooks/whatsapp_controller.rb:7-18`) → `Webhooks::WhatsappEventsJob` (`app/jobs/webhooks/whatsapp_events_job.rb:8-97`) → `Whatsapp::IncomingMessageWhatsappCloudService` / `IncomingMessageService` → `Whatsapp::IncomingMessageBaseService#create_regular_message` (`app/services/whatsapp/incoming_message_base_service.rb:93-98`) → `@message.save!`. **Plugent AI NOT called.**
- **Website Widget:** `Api::V1::Widget::MessagesController#create` (`app/controllers/api/v1/widget/messages_controller.rb:11-15`) → `@message.save!`. **Plugent AI NOT called.**
- **Captain & AgentBot Status in CE Fork:** `PlugentBrain/enterprise/` is absent (`ChatwootApp.enterprise? == false`). Only residual non-functional Captain CE scaffolding exists (e.g., `TasksController` referencing missing `Captain::*Service` classes). `AgentBot` is fully present in CE (`bot_type: :webhook` only, dispatched via `AgentBotListener` → `AgentBots::WebhookJob`, driving `Conversation#status = :pending` and `bot_handoff!`).
- **Universal Future Integration Point:** Every live channel converges on `Message#execute_after_create_commit_callbacks` (`app/models/message.rb:395-403`) → `Dispatcher#dispatch(MESSAGE_CREATED)` (`app/dispatchers/dispatcher.rb:15-18`), fanning out to `SyncDispatcher` (`ActionCableListener`, `AgentBotListener`) and `AsyncDispatcher` (`EventDispatcherJob`, `app/dispatchers/async_dispatcher.rb:11-24`). Creating an outgoing `Message` (`message_type: :outgoing, private: false`, non-`User` sender so `Message#human_response?` stays false) automatically triggers `Message#send_reply` (`app/models/message.rb:469-473`) → `SendReplyJob` (`app/jobs/send_reply_job.rb:18-40`) to deliver replies to Facebook/Instagram/WhatsApp/Widget. Future integration would attach an async listener in `AsyncDispatcher` (or an internal in-process `AgentBot` mode), filtering `message.incoming? && !message.private? && message.content_attributes['external_echo'].blank?`, **after resolving the owner-actor RLS blocker detailed in Section L**.

---

## G. Source of Truth — Where Business Information Lives

| Category | Storage (Table / Model / File) | Owner Create/Update Path | Tenant Association | How AI Retrieves It | Reaches LLM? | Live vs Cached | Multiple Versions / Authoritative | Missing Behavior | Classification |
|---|---|---|---|---|---|---|---|---|---|
| **Shop identity** | `public.accounts` (`Account`: `id`, `name`, `status`) | Chatwoot onboarding / Account settings | `accounts.id` | `ShopContext.with(... &:name)` (`grounded_reply.rb:114`) | **NO** (Ruby disclosure prefix only) | Live DB query | Single authoritative | Generic disclosure `"I'm the shop's AI assistant."` | Authoritative source of truth |
| **Business description / template** | `plugent.setup_profiles` (`Plugent::SetupProfile`, `template_key` only; **no description column**) | `PATCH /plugent/setup` (`SetupController`, `Setup.vue`) | `account_id` + RLS | **NEVER retrieved by AI** (used only to seed default `tone` & pick CSV template) | **NO** | N/A | Single authoritative (`template_key` only); free-text description **not implemented** | Ignored | Authoritative (template) / **Not implemented** (description) |
| **Brand personality (`tone`)** | `plugent.business_settings.tone` (`friendly`/`professional`) | `PATCH /plugent/settings` (`SettingsController`, `Setup.vue`) | `account_id` + RLS | **NEVER retrieved by AI** | **NO** | N/A | Stored in DB, unused by AI | Ignored | Authoritative (stored) / **Not implemented** in AI |
| **AI instructions** | `plugent.business_settings.instructions` (`text`, ≤4,000 chars) | `PATCH /plugent/settings` (`SettingsController`, `Setup.vue`) | `account_id` + RLS | **NEVER retrieved by AI** | **NO** | N/A | Stored in DB, unused by AI | Ignored | Authoritative (stored) / **Not implemented** in AI |
| **Default language** | `plugent.business_settings.language` (`en`/`bn`) | `PATCH /plugent/settings` (`SettingsController`, `Setup.vue`) | `account_id` + RLS | **NEVER retrieved by AI**; `Router#language_for` guesses from buyer message, defaulting to `'en'` | **NO** (only detected message language sent) | N/A | Stored DB default vs per-turn regex detection | Defaults to `'en'` | Authoritative (stored) / **Hardcoded** fallback in AI |
| **Products (core)** | `plugent.catalogue_items` (`Plugent::CatalogueItem`: `kind`, `name`, `sku`, `normalized_sku`, `status`, `price_mode`, `price_bdt`, `stock`, `category`, `revision`) | `CatalogueController`, `CatalogueImportsController`, `Catalogue.vue`/`Details`/`Import` | `account_id` + RLS | `Retrieval#matching_items`, `#sales`, `#offer` (`status: 'visible'`) | Only pre-rendered price/stock string in `:tailored` (`{{F1}}`) | Live DB query (re-checked post-LLM) | Single authoritative | `catalogue_not_found` or `product_uncertain` | Authoritative source of truth + AI-retrieved context |
| **Product categories** | `plugent.catalogue_items.category` (`varchar(100)`) + hardcoded `Router::CATEGORY` (5 keys) | `CatalogueController`, `CatalogueDetails.vue` | `account_id` + RLS | `Retrieval#sales` filters `category:` **only for 5 hardcoded categories** (`shirts`, `headphones`, `blenders`, `jackets`, `coats`) | Only `[category]` tag in 2-item cross-category compare | Live DB query | **Dual mismatch:** arbitrary DB strings vs 5-key hardcoded `Router::CATEGORY` | Category search silently fails (`lookup`) for any other category (e.g., `panjabi`) | Authoritative (DB) + **Hardcoded information** (router) |
| **Product descriptions** | `plugent.catalogue_items.description` (`text`, ≤4,000 chars) | `CatalogueController`, `CatalogueDetails.vue` | `account_id` + RLS | **NEVER retrieved by AI** (`Retrieval#catalogue_facts` omits `:description`) | **NO** | N/A | Stored in DB, unused by AI | Cannot answer description questions | Authoritative (stored) / **Not implemented** in AI |
| **Product attributes (`custom_fields`)** | `plugent.catalogue_items.custom_fields` (`jsonb`, ≤20 keys) | `CatalogueController`, `CatalogueCsv`, `CatalogueDetails.vue` | `account_id` + RLS | **ONLY** `assistant_aliases` (in `Retrieval#lexical_items`) & `colour` (in `PhotoMatches`). All other attributes (`material`, `ram_gb`, `warranty_months`, `allergens`, `shade`, etc.) **NEVER read** | **NO** | Live DB query (aliases/colour only) | Stored in DB; `material`/`leather`/`durability` hits hardcoded `:unknown_attribute` | Hardcoded refusal (`attribute_unrecorded`) | Partially AI-retrieved (`assistant_aliases`, `colour`) / **Not implemented** (all other fields) |
| **Product variants** | `plugent.catalogue_variants` (`options` jsonb, `option_signature`, `price_bdt`, `stock`, `revision`) | `CatalogueVariantsController`, `CatalogueDetails.vue` | `(account_id, catalogue_item_id)` FK + RLS | `Retrieval#catalogue_facts` (max 12 variants/item); `GroundedReply#select_variant` requires exact 1 match on `size`/`color` | Only pre-rendered variant price/stock string | Live DB query | Single authoritative | `item_option_unavailable` (even when multiple variants match partial option!) | Authoritative source of truth + AI-retrieved context |
| **Prices** | `catalogue_items.price_bdt` + `catalogue_variants.price_bdt` (`numeric(12,2)`) + `price_mode` (`fixed`/`quote`) | `CatalogueController`, `CatalogueVariantsController`, `CatalogueImport` | `account_id` + RLS | `Retrieval#catalogue_facts` & `select_fact` (live re-check after LLM) | Only pre-rendered `৳...` string in `:tailored` | Live DB query | Item base price vs variant override; `faq()` blocks prices inside knowledge entries | `quote` template or `item_price_unavailable` / `missing_data` | Authoritative source of truth + AI-retrieved context |
| **Discounts / Timed Offers** | `plugent.knowledge_entries` (`timed_offer: true`, `expires_at` required) | `KnowledgeController`, `KnowledgeIntake.vue` | `account_id` + RLS | `Retrieval#offer` (only `active: true, private_entry: false, expires_at > now`, max 25 rows, single unambiguous winner) | **NO** (`finish_offer` never calls LLM) | Live DB query | Text notices only; no structured discount % or coupon engine | `"The shop has not announced a matching offer yet."` + base price | Authoritative (text offers) / **Not implemented** (structured discounts) |
| **Stock** | `catalogue_items.stock` + `catalogue_variants.stock` (`integer`, nullable) | `CatalogueController`, `CatalogueVariantsController`, `CatalogueImport` | `account_id` + RLS | `Retrieval#catalogue_facts` / `Retrieval#sales` (`stock >= 1`) | Only pre-rendered stock string | Live DB query | No order-decrement mechanism exists | `item_stock_unavailable` if `nil`, `:zero` template if `0` | Authoritative source of truth + AI-retrieved context |
| **Product images** | `plugent.catalogue_images` (`bytes` bytea WebP ≤5 MiB, `photo_embedding` `vector(512)`) | `CatalogueImagesController`, `CatalogueDetails.vue`, `IndexCataloguePhotoJob` | `(account_id, catalogue_item_id)` FK + RLS | `PhotoMatches#ranked_cards` (`pgvector` cosine) + `PhotoWarmHue` (`bytes`) | **NO** (photos never sent to LLM) | Live DB query (embeddings computed async) | Authoritative `bytes` + derived `photo_embedding` | `image_missing` readiness warning; `photo_no_match` | Authoritative (`bytes`) + Derived (`photo_embedding`) |
| **Delivery charges** | `plugent.business_settings` (`delivery_fee_bdt`, `delivery_fee_inside_dhaka_bdt`, `delivery_fee_outside_dhaka_bdt`) | `SettingsController`, `Setup.vue` | `account_id` + RLS | `Retrieval#delivery_facts` → `GroundedReply#delivery` | Only pre-rendered fee string | Live DB query | Single authoritative (falls back to flat fee if either Dhaka fee is `nil`) | `missing_data` if no `BusinessSetting` row | Authoritative source of truth + AI-retrieved context |
| **Delivery locations / zones** | Static JSON file `PlugentBrain/config/plugent_delivery_zones.json` (10 pilot entries only) | **Not owner-configurable** (checked-in repo file only) | Global (not per-shop!) | Re-read & `JSON.parse`d from disk on every call (`router.rb:262`, `grounded_reply.rb:813`) | **NO** | Live disk read | Hardcoded global pilot file | `:uncertain` → ask area once → handoff | **Hardcoded information** |
| **Return policies / FAQs / Business policies** | `plugent.knowledge_entries` (`kind`: `faq/policy/hours/delivery/other`, `title`, `body`, `aliases`, `active`, `private_entry`, `category`, `catalogue_item_id`) | `KnowledgeController`, `KnowledgeIntake.vue`, `Setup.vue` | `account_id` + RLS | `Retrieval#knowledge_facts` (`ILIKE` title, then all-word AND on title/body/aliases; `faq()` requires **exactly 1 match** & filters out `address`/phones/URLs/`৳`/`BDT`/`stock`/prices) | Only pre-rendered `body` in `:tailored` | Live DB query | Single DB table, heavily censored at save (`save_entry!`) and read (`faq()`) | `missing_data` / `UNVERIFIED_SERVICE` | Authoritative (DB) + AI-retrieved context (severely censored) |
| **Orders** | **NONE** | None | None | None (`order_status` → handoff; `order_lookup` → decline) | **NO** | N/A | None | Handed off / declined | **Not implemented** |
| **Customer information** | Chatwoot `public.contacts` / `contact_inboxes` (live inbox only); Test Chat uses `"preview-owner:<actor_id>"` | Chatwoot inbox / contacts UI | `contacts.account_id` (Chatwoot app-scoped, no RLS) | **NEVER read by Plugent AI** | **NO** | N/A | Chatwoot contacts unconnected to Plugent | N/A | Authoritative (Chatwoot) / **Not implemented** in Plugent AI |
| **Conversation records** | Chatwoot `public.conversations` & `messages` (live only); Test Chat turns & state live **only in Redis** (`PreviewTurns`, `ConversationState`, 30-min TTL) | Test Chat UI (`PreviewTurns`) / Chatwoot inbox | Redis key prefixed with `account_id` (+ `actor_id` for turns) | `ConversationState#remembered_context` (only 4 tiny keys: `item[:variant]`, `area`, `pair`, `zone_question`) | **NO** (never sent to LLM) | Ephemeral Redis cache (30-min TTL preview) | Split: PG Chatwoot conversations vs Redis Test Chat (unconnected) | Starts blank; Redis error returns `suppressed / conversation_state_unavailable` | Cached/ephemeral state (Test Chat); **Not implemented** (Plugent transcript persistence) |

---

## H. RAG and Knowledge Retrieval

**Definitive Finding (`VERIFIED IMPLEMENTATION`):** **There is NO text RAG architecture in Plugent.**
- No document chunking, no text embedding model, no text vector column, no semantic or hybrid (BM25 + vector) search, and no reranker exist for products, FAQs, or business policies.
- **`pgvector` (`vector(512)`) exists ONLY on `plugent.catalogue_images.photo_embedding`** (`db/plugent/catalogue_photo_schema_v1.rb:7`) for local CLIP ViT-B/32 visual product-photo matching (`docker/plugent-photo/encoder.py`, `photo_matches.rb:95-111`), queried via `neighbor` (`has_neighbors :photo_embedding, dimensions: 512`) with **no HNSW/IVFFlat vector index** (per-shop sequential cosine scan).

### What Performs Text Retrieval Today
1. **Product Retrieval (`app/services/plugent/assistant/retrieval.rb:132-176`):**
   - Exact `normalized_sku` lookup OR remembered `item_id` OR `lexical_items(scope, text)`.
   - `lexical_items` extracts tokens `>= 3` chars, queries `name ILIKE '%word%' OR custom_fields->>'assistant_aliases' ILIKE '%word%'` (`OR` across tokens, limit 51 — **if `candidates.size > 50`, returns `[]`!**).
   - `matching_names` (`retrieval.rb:164-172`) then requires an **exact contiguous word-window match** of an entire `item.name` (split by `/`) or an entire `assistant_aliases` entry. Partial queries (e.g., `"panjabi"` against `"Black Cotton Panjabi"`) fail completely.
   - Category search (`sales_rows`, `retrieval.rb:70-87`) works **only for 5 hardcoded categories** in `Router::CATEGORY` (`shirts`, `headphones`, `blenders`, `jackets`, `coats`).
2. **Knowledge / FAQ / Policy Retrieval (`retrieval.rb:193-240`):**
   - Filters `Plugent::KnowledgeEntry.where(account_id:).published_for_reply.applicable_to(item)` in 3 tiers: item-specific → category-specific → shop-wide.
   - First attempts `title ILIKE '%term%'` (typically 1 of 6 hardcoded `Router::FAQ` strings: `'opening'`, `'payment'`, `'return'`, `'discount'`, `'warranty'`, `'service coverage'`).
   - Falls back to `title_and_body_matches(scope, text)`: strips 33 hardcoded stopwords (`KNOWLEDGE_STOPWORDS`), keeps tokens `>= 3` chars, **aborts and returns `nil` if `words.size > 8`**, and applies **logical AND across every remaining word** against `title`, `body`, and `aliases` via `normalize()` + Bengali digit translation + `ILIKE`.

### Failure Modes on Unstructured Policies, FAQs, Descriptions, and Instructions
1. **Strict 1-entry rule (`grounded_reply.rb:779`):** `faq(entries)` begins with `return unless entries.one?`. If 2 published knowledge entries match a query (e.g., "Return Policy" and "Exchange Policy"), **both are discarded** and the AI responds that the info is unavailable.
2. **Read-time censorship (`grounded_reply.rb:783-786`):** `faq()` silently drops ANY published knowledge entry whose body contains a URL (`http`/`www.`), `@`, BD phone number, `address`/`ঠিকানা`, `trx id`, `৳`, `BDT`, `TK`, `টাকা`, `stock`/`স্টক`, `delivery fee`/`shipping fee`, or `price`/`cost`/`charge`/`দাম` near a digit. Standard shop policies (pickup address, advance payment in taka, free-delivery threshold, exchange fee) are silently killed at reply time.
3. **Save-time misclassification (`knowledge_controller.rb:55-60`, `knowledge_text.rb:11-25`):** `save_entry!` forces `private_entry = true` when `KnowledgeText.private?` matches ordinary public words like `address`, `road`, `house`, `cost`, `ঠিকানা`, hiding legitimate FAQs from replies; and forces `timed_offer = true` when `KnowledgeText::OFFER` matches `offer` or `discount`, causing `422 invalid_fields` unless `expires_at` is set (e.g., *"We do not offer returns on altered items"*).
4. **Category case-sensitivity mismatch (`knowledge_entry.rb:12,35` vs `catalogue_item.rb:10`):** `KnowledgeEntry` lowercases `category` via `normalizes :category`, whereas `CatalogueItem` does not; `KnowledgeEntry.applicable_to(item)` queries exact `category: item.category`, missing category-scoped policies whenever an item's category has uppercase letters.
5. **Unretrieved fields:** `catalogue_items.description`, `catalogue_items.custom_fields` (other than `assistant_aliases` and `colour`), and `business_settings.instructions` are never indexed or queried.

---

## I. Exact LLM Request and Response Lifecycle

### Code Paths Constructing LLM Requests
1. **Customer Reply Path:** `GroundedReply#generate` (`grounded_reply.rb:545-567`) → `ProviderRouter#call` (`provider_router.rb:34-53`) → `Gemini#build_request` (`gemini.rb:17-34`) or `Groq#build_request` (`groq.rb:16-52`).
2. **Owner Knowledge Drafting Path:** `Plugent::KnowledgeDrafts#request_rows` (`knowledge_drafts.rb:52-56`) → `ProviderRouter#call(..., mode: :drafts)`.
3. **Prompts & Schemas:** `Plugent::Assistant::ProviderPrompts` (`provider_prompts.rb:6-71`) defines 6 modes: `:drafts`, `:interpret`, `:tailored`, `:compose`, `:extract`, `:wording`.

### Exact Separation of What Reaches the LLM
| Component | Sent to LLM? | Exact Code Evidence |
|---|---|---|
| **A. System instructions** | **YES** — fixed 1–4 sentence task prompt per mode | `provider_prompts.rb:6-21` |
| **B. Business-specific configuration** (shop name, description, tone, AI instructions, default language) | **NO — ZERO SENT.** | Never passed into `facts` or `PROMPTS`. |
| **C. Retrieved product & business info** | **ONLY pre-rendered template strings** (`"F1" => "Cotton Polo Shirt ৳635."`) in `:tailored` / `:compose` (or a single key-value hash in legacy `:wording`). Never raw DB records, descriptions, variants, or full catalogue. | `tailored_reply.rb:64-66,121-123`; `grounded_reply.rb:500,514` |
| **D. Knowledge retrieval results** | **ONLY as a pre-rendered `"F1"` string** if Rails already matched 1 unambiguous, uncensored FAQ before calling `:tailored`. Never raw chunks or multi-doc retrieval. | `grounded_reply.rb:624-625` |
| **E. Conversation history** | **NO — ZERO SENT.** Single-turn stateless request (`contents` length 1 in Gemini; 1 system + 1 user message in Groq). | `gemini.rb:28`; `groq.rb:28-29` |
| **F. Current customer message** | **Conditional & truncated:** In `:interpret` (only when `lookup` returned `nil`, `<=400` chars, not `private?`), sent as `facts: { text: message }`. In `:tailored`, sent as `facts.question` truncated to **280 chars** (omitted entirely if `SENSITIVE` or `KnowledgeText.private?` matches). In `:compose`/`:wording`, **NOT sent**. | `grounded_reply.rb:463-466`; `tailored_reply.rb:61` |
| **G. Tool definitions & schemas** | **NO — ZERO SENT.** No `tools` or `functionDeclarations` exist anywhere. | Verified in `gemini.rb` & `groq.rb`. |
| **H. Other metadata** | `language` (`en`/`bn`/`banglish`/`mixed`), `focus` (`comparison`/`repair`/`offer`/`delivery`/`occasion`/`general`), hardcoded `allowed_frames`, hardcoded `general_advice`. | `tailored_reply.rb:64-66` |

### Representative Actual Request Payloads (From Source Code)

#### 1. Gemini (`:tailored` mode) — `POST https://generativelanguage.googleapis.com/v1beta/models/gemini-3.1-flash-lite:generateContent`
Headers: `x-goog-api-key: [REDACTED]`, `Content-Type: application/json` (`gemini.rb:17-34`).
```json
{
  "systemInstruction": {
    "parts": [
      {
        "text": "Write a short tailored reply in the requested language. Put each verified fact exactly once in its own clause using {{F1}}-style placeholders. Use a suitable allowed frame before a placeholder, or leave it bare. Use each frame at most once, and prefer bare placeholders when a transition would repeat the fact. You may add one approved general-advice clause. List the fact IDs used. Never add a value, shop claim or commitment."
      }
    ]
  },
  "contents": [
    {
      "parts": [
        {
          "text": "{\"language\":\"banglish\",\"facts\":{\"question\":\"Polo shirt dam koto ar delivery charge koto?\",\"focus\":\"delivery\",\"facts\":{\"F1\":\"Polo Shirt ৳635.\",\"F2\":\"Banani te delivery charge ৳60.\"},\"allowed_frames\":[\"Compare korar jonno,\",\"Budget-er jonno,\",\"Stock-er byapare,\",\"Delivery-er jonno,\",\"Policy-er byapare,\",\"Ja confirm korte parchi:\",\"Aro ekta kotha:\"],\"general_advice\":[\"Khoroch compare korle total-e delivery dhorun.\"]}}"
        }
      ]
    }
  ],
  "generationConfig": {
    "candidateCount": 1,
    "maxOutputTokens": 256,
    "thinkingConfig": { "thinkingLevel": "MINIMAL" },
    "responseMimeType": "application/json",
    "responseSchema": {
      "type": "OBJECT",
      "properties": {
        "clauses": { "type": "ARRAY", "items": { "type": "STRING" } },
        "sources": { "type": "ARRAY", "items": { "type": "STRING" } }
      },
      "required": ["clauses", "sources"]
    }
  }
}
```

#### 2. Groq (`:tailored` mode) — `POST https://api.groq.com/openai/v1/chat/completions`
Headers: `Authorization: Bearer [REDACTED]`, `Content-Type: application/json` (`groq.rb:16-64`).
```json
{
  "model": "openai/gpt-oss-20b",
  "max_completion_tokens": 512,
  "reasoning_effort": "low",
  "temperature": 0,
  "messages": [
    {
      "role": "system",
      "content": "Write a short tailored reply in the requested language. Put each verified fact exactly once in its own clause using {{F1}}-style placeholders. Use a suitable allowed frame before a placeholder, or leave it bare. Use each frame at most once, and prefer bare placeholders when a transition would repeat the fact. You may add one approved general-advice clause. List the fact IDs used. Never add a value, shop claim or commitment."
    },
    {
      "role": "user",
      "content": "{\"language\":\"banglish\",\"facts\":{...}}"
    }
  ],
  "response_format": {
    "type": "json_schema",
    "json_schema": {
      "name": "tailored",
      "strict": true,
      "schema": {
        "type": "object",
        "properties": {
          "clauses": {
            "type": "array",
            "items": {
              "type": "string",
              "enum": [
                "{{F1}}", "{{F2}}",
                "Compare korar jonno, {{F1}}", "...",
                "Khoroch compare korle total-e delivery dhorun."
              ]
            }
          },
          "sources": {
            "type": "array",
            "items": { "type": "string", "enum": ["F1", "F2"] }
          }
        },
        "required": ["clauses", "sources"],
        "additionalProperties": false
      }
    }
  }
}
```
*Note on Groq vs. Gemini difference:* Groq enforces `strict: true, additionalProperties: false` and dynamically constrains `clauses.items.enum` to the exact Cartesian product of `slots + (allowed_frames × slots) + general_advice` (`groq.rb:44-50`), making it impossible for Groq to emit a single non-allowlisted word. In `:interpret` mode, Groq appends `'none'` to `topic.enum` and strips `'topic'` if `intent != 'faq'` (`groq.rb:43,79-89`).

#### 3. Gemini / Groq (`:interpret` mode — when deterministic `lookup` returns `nil`)
`facts` is simply `{ "text": "<buyer message up to 400 chars>" }`, and the schema allows ONLY `{ "intent": "price|stock|faq|delivery|unknown", "topic": "opening|payment|return|discount|warranty" }`.

#### 4. Gemini / Groq (`:drafts` mode — Owner Knowledge Intake only)
`KnowledgeDrafts#try_model` (`knowledge_drafts.rb:33-50`) sends up to 8 pre-split non-private clauses (`item_id`, `text`, extracted `numbers`, extracted `dates`) with `maxOutputTokens: 768` (Gemini) / `max_completion_tokens: 1500` (Groq), expecting verbatim `excerpt`, substring `title`, verbatim `numbers`/`dates`, `kind`, `scope`, `subject`, `confidence`, `private_entry`, and `flags`.

### Provider Selection, Failover, Validation & Post-Processing
- **Allowlisted models (hardcoded in `RATES`):** Only `'gemini-3.1-flash-lite'` (`gemini.rb:6`, `[$0.25, $1.50]`/M) and `'openai/gpt-oss-20b'` (`groq.rb:6`, `[$0.17, $0.36]`/M). Any other model string sets `@model = nil` → `configured? == false`.
- **Selection & failover (`provider_router.rb:10-59`):** Reads `PLUGENT_PRIMARY_PROVIDER` (default `'gemini'`) and `PLUGENT_FALLBACK_PROVIDER` (default `nil`). Shared 5-second absolute deadline (`DEADLINE_SECONDS = 5`), `http.max_retries = 0`. Fails over to fallback **only** on HTTP `429` or `503` within `1.0` second (`FAST_REJECTION_SECONDS`). Timeouts, `400`, `500`, SSL/network errors, or invalid JSON do NOT fail over — they fall back to deterministic Rails templates. In-memory per-process `ProviderCircuit` (`provider_circuit.rb`) opens after 3 consecutive failures for 30s (`FAILURE_LIMIT = 3`, `COOLDOWN_SECONDS = 30`).
- **Response validation & post-processing:**
  - `ProviderAdapter#validate_output` requires `STOP`/`stop` finish reason and valid JSON object.
  - `TailoredReply#render` (`tailored_reply.rb:68-166`) rejects any clause containing prose outside `FRAMES` + `{{F1..F5}}` + `ADVICE`, substitutes Rails's own strings into `{{Fn}}`, verifies `ClaimNumbers.call(rendered) == ClaimNumbers.call(segments)`, enforces `<= 650` chars, `<= 1` question mark, and unique openers.
  - `GroundedReply` **re-queries DB facts after the LLM call** (`grounded_reply.rb:365,424,626`); if any fact changed mid-call, it discards the model output and restarts with refreshed facts (`facts_refreshed`).
  - `GroundedReply#complete` (`grounded_reply.rb:858-894`) converts digits to Bengali when `local_digits`, adds `।`, appends `next_step` (if `!open_questions`), and prepends one-time AI disclosure.
- **Can tool results return to the LLM for another decision?** **NO.** `GroundedReply#generate` (`grounded_reply.rb:546`) hard-caps `call_count` at 1 (`return [nil, 'call_limit'] if run[:call_count].positive?`).

---

## J. Agentic Capability Assessment

**Independent Verdict (`VERIFIED IMPLEMENTATION`):** **Plugent is NOT an agentic AI system.** It is a deterministic regex-and-template responder with an optional (disabled-by-default) single-shot JSON enum/slot helper.

| Agentic Criterion | Actual Verdict | Code Evidence |
|---|---|---|
| Understand customer intent | **Regex-driven (minimal LLM fallback)** | `Router#call` uses ~40 regexes. Opt-in `:interpret` only runs when `lookup` fails and can only output 5 enum values (`price/stock/faq/delivery/unknown`) + 5 FAQ topics. |
| Choose appropriate backend functions | **NO (LLM cannot)** | Rails `Router` & `Interpreter::ROUTES` deterministically select retrieval paths. |
| Invoke tools | **NO** | Zero tool definitions or execution dispatchers exist. |
| Provide structured tool arguments | **NO** | LLM cannot output product names, SKUs, sizes, colors, delivery areas, budgets, or variant IDs. |
| Receive actual tool results | **NO** | LLM only receives pre-rendered template strings after deterministic retrieval finishes. |
| Call additional tools based on previous results | **NO** | Hard cap `call_count == 1` (`grounded_reply.rb:546`); no loop exists. |
| Perform bounded multi-step operations | **NO** | `Router#compound_routes` splits 2–4 clauses purely by punctuation/conjunction regex in one pass. |
| Maintain state across operations | **Minimal (4 Redis keys only)** | `ConversationState` stores only last single `item[:variant]`, `area`, `pair`, `zone_question`, `waiting_for_human`. Cannot track multi-turn slot filling. |
| Handle failed tool calls | **Static templates only** | No tools exist; retrieval misses return static `MISSING`/`FALLBACK` strings. |
| Ask meaningful follow-up questions | **NO (static generic templates only)** | Cannot ask contextual narrowing questions (e.g., `"Ki color pochondo?"` / `"Kon size lagbe?"`); only emits fixed prompts (`"Which product or service?"`, `"Which area or thana?"`, `"Maximum budget in digits?"`). |
| Escalate to a human | **Regex/rule-based (preview flag only)** | `HANDOFF`, `HUMAN_REQUEST`, `PAYMENT`, `GAS_EMERGENCY`, `MISSED_VISIT`, `BANGLA_BOOKING`, 2nd unresolved delivery zone set Redis `waiting_for_human` and suppress preview turns. No live inbox routing/notification. |

**Taxonomy Breakdown of Actual Reply Generation:**
- **Deterministic logic + regex routing + template replies:** 100% of default behavior (`model_written_replies = false`), ~95%+ even when enabled.
- **Structured LLM output (constrained enum/slot arranger):** Present behind opt-in flag (`:interpret`, `:tailored`, `:compose`, `:drafts`).
- **Free-form LLM-generated text:** **0%** (explicitly rejected by `TailoredReply#render`).
- **Genuine LLM tool orchestration / Autonomous business actions:** **0%**.

---

## K. Conversation Memory and Customer Experience

### Actual Conversation Continuity (`VERIFIED IMPLEMENTATION`)
- **History storage & retrieval:** **NONE.** Neither PostgreSQL nor Redis stores message transcripts for `GroundedReply`. `PreviewTurns`'s Lua `CLAIM` deletes buyer `text` from Redis the moment Sidekiq claims the turn (`preview_turns.rb:14`).
- **Short-term memory:** `ConversationState` (`conversation_state.rb:36-67`) stores 3 Redis string keys (30-min TTL for `preview:*`, no TTL for non-preview): `:item` (`"<item_id>"` or `"<item_id>:<variant_id>"`), `:area`, `:pair` (`"<id1>,<id2>"`), plus hash fields `disclosed`, `reason`, `zone_question`.
- **Long-term memory:** **NONE.**
- **Partial selections & product reference survival:** Only persists `item_id` when a turn returned a single `item` source ref, and `variant_id` ONLY when a single exact variant matched (`grounded_reply.rb:752,896-912`). Cannot remember partial options (e.g., color without size). Even worse, `Router#call` (`router.rb:94`) **only loads `context[:item_id]` if the new turn matches `referential?` (`this`/`that one`/`it`/`eta`/`oita`/etc.) OR `variant_follow_up?` (`what about...`/`and in...`/correction prefix `no`/`actually`)** — natural elliptical follow-ups drop `item_id` completely!
- **Customer & business isolation:** Redis keys embed `account_id` + `SHA256(conversation_key)` (`conversation_state.rb:72`).
- **Token limits:** No history windowing exists because zero history is sent. Hard caps: 2,000-char message, 3,000-byte LLM fact JSON, 256/512 output tokens.

### Turn-by-Turn Evaluation of the Target Panjabi Conversation (`VERIFIED IMPLEMENTATION`)

| Turn | Customer Message | Target Experience | What Actual Code Does | Exact Code-Level Reason | Result |
|---|---|---|---|---|---|
| **1** | `Bhai, ekta panjabi dekhte chai.` | Show panjabis or ask `"Ki color pochondo?"` | Returns `no_match / catalogue_not_found`: `"Ami <Shop>-er AI assistant. Amader catalogue-e pai nai. Product-er naam ba photo pathan."` *(Even if 1 product were literally named `"Panjabi"`, returns `"Shop-er catalogue-e ekta match peyechi."` — never lists colors or asks preference.)* | (1) `Router::CATEGORY` (`router.rb:61-65`) has ONLY 5 categories (`shirts`, `headphones`, `blenders`, `jackets`, `coats`) — no `panjabi`. (2) `Router::FIND` (`router.rb:55`) matches `dekhan|dekhen|dekhate`, NOT `dekhte`. (3) `Retrieval#matching_names` (`retrieval.rb:164-172`) requires the entire saved product name phrase; `"Black Cotton Panjabi"` fails to match `"panjabi"`. (4) `lookup` (`grounded_reply.rb:726-731`) never inspects variants or asks clarifying attribute questions. | **FAILS** |
| **2** | `Black.` | Remember panjabi + black; ask `"Kon size lagbe?"` | Returns `no_match / catalogue_not_found`. *(Even if Turn 1 saved `item_id` AND buyer wrote `"Black ase?"` to satisfy `referential?`, if Black comes in M, L, XL, `select_variant` requires `matches.one?` → returns `item_option_unavailable`: `"Ei size ba color-er info catalogue-e nei."`!)* | (1) Bare `"Black."` fails both `referential?` and `variant_follow_up?` (`router.rb:94,177-188`), dropping `item_id`. (2) `select_variant` (`grounded_reply.rb:767-776`) returns `nil` when `matches.size > 1`, falsely claiming the color isn't listed. (3) `ConversationState` cannot store partial attribute `{ color: 'black' }`. | **FAILS** |
| **3** | `L.` | Combine panjabi + black + L; check variant | Returns `no_match / catalogue_not_found`. | (1) `Router::VARIANT` (`router.rb:51`) does NOT match bare `"L"` (only `xs|xl|xxl` match without the word `size`). (2) `referential?` & `variant_follow_up?` are false → `item_id` dropped. (3) Token `"l"` is `< 3` chars → `lexical_items` returns `[]` (`retrieval.rb:149`). (4) `"Black"` from Turn 2 was never stored. | **FAILS** |
| **4** | `Dam koto?` | Correct price of selected Black L variant | Returns `clarify / product_uncertain`: `"Kon product ba service? Naam ba code bolben?"` *(Works ONLY if Turn 3 had already resolved a single exact `item_id:variant_id` AND buyer included an explicit pronoun like `"Etar dam koto?"`.)* | `Router#call` (`router.rb:94`) does NOT carry over `item_id` for bare `"Dam koto?"` because `referential?("dam koto?")` is `false`. Without `item_id`/`query`, `finish_fact` (`grounded_reply.rb:608`) asks which product. | **FAILS** |
| **5** | `Material ki?` | Actual material from catalogue | Returns `catalogue_not_found` (no pronoun → `item = nil`) OR, even with `"Etar material ki?"`, **hardcoded refusal** (`no_match / attribute_unrecorded`): `"Ei tothyo shop-er catalogue-e deya nei. Eta niye shop-er ekjon staff-er help nin."` | (1) `Router#call` (`router.rb:112`) maps `material|leather|reviews|durability` to `intent: 'recorded_attribute'`. (2) `select_fact` (`grounded_reply.rb:722`) **unconditionally returns `:unknown_attribute`** without checking `description` or `custom_fields['material']`. (3) `Retrieval#catalogue_facts` never loads `description` or `custom_fields`. | **FAILS (100% impossible)** |
| **6** | `Dhakar baire delivery koto?` | Actual shop `delivery_fee_outside_dhaka_bdt` | **FAILS** (when zoned Dhaka fees are configured): returns `clarify / delivery_zone_uncertain`: `"Delivery kon area ba thana-e?"`, and escalates to human on turn 2 (`would_handoff / delivery_zone_unresolved`). *(Works ONLY if shop uses a single flat `delivery_fee_bdt` with inside/outside fees `nil`.)* | `Router#mapped_area` & `GroundedReply#delivery_zone` (`router.rb:261-271`, `grounded_reply.rb:795-824`) ONLY match entries in `config/plugent_delivery_zones.json`. `"Dhakar baire"` / `"outside Dhaka"` is absent from that 10-entry file, so `delivery_zone(nil)` returns `:uncertain` even though `delivery_fee_outside_dhaka_bdt` exists in DB! | **FAILS** (with zoned fees) |

**Summary:** **0 of 6 turns succeed** under realistic Bangladeshi shop data.

### Additional Customer Experience Scenarios
- **Product switching:** Only overwrites `:item` when the new turn returns a single `item` source ref (or clears it when an explicit SKU misses; `grounded_reply.rb:617,907-912`). Failed or multi-match searches leave the old `:item` stuck in Redis.
- **Multiple matching products:** `select_fact` requires `snapshot[:catalogue].one?` (`grounded_reply.rb:723`). If 2+ products match a price/stock/lookup query, none are displayed; buyer gets a generic miss/clarify prompt.
- **Ambiguous questions & missing product info:** Emits repetitive static templates (`"Kon product ba service? Naam ba code bolben?"` or `"Contact staff"`).
- **Missing stock (`stock: nil`):** `select_fact` returns `item_stock_unavailable`; `Retrieval#sales` (`retrieval.rb:36`) filters `where(stock: 1..)`, hiding all untracked-stock products from budget/cheaper/compare/category discovery!
- **Unknown delivery areas:** Only 5 zones resolve (`Banani DNCC`, `Dhanmondi DSCC`, `Wari DSCC`, `Rajshahi city`, `Chattogram/ctg`). Every other area (`Uttara`, `Gulshan`, `Mirpur`, `Mohammadpur`, `Sylhet`, `Khulna`, or unqualified `"Banani"`/`"Dhanmondi"`) fails to `:uncertain` then hands off.
- **Language switching:** Per-turn regex detection (`router.rb:81-87`) works for listed words, but unlisted Banglish (`"panjabi dekhao"`, `"Black."`, `"L."`) drops back to `'en'`, ignoring `business_settings.language`.
- **Repetitive responses & unsupported claims:** Strict templates/slot-validation prevent hallucinated prices/numbers (0 fabricated numbers), at the cost of repetitive stock copy and frequent false refusals (`item_option_unavailable`, `attribute_unrecorded`, `missing_data`).

---

## L. Multi-Tenant Security

### Verified Isolation Mechanisms (`VERIFIED IMPLEMENTATION`)
1. **Authentication (`base_controller.rb:5-24`):** All Plugent routes skip API/bot access-token auth and enforce `!authenticate_by_access_token? && current_user.is_a?(User)` via DeviseTokenAuth headers (mitigating cookie CSRF). Unknown params rejected (`422`); sensitive fields scrubbed from logs (`filter_parameter_logging.rb:10`).
2. **Account Ownership & Authorization (`shop_context.rb:8-47`):** No Pundit policies exist; all Plugent controllers call `Plugent::ShopContext.with`. Enforces non-nested top-level transaction, disables AR query cache (`Account.uncached`), locks active `accounts` (`FOR UPDATE` writes / `FOR SHARE` reads) and `account_users` (`FOR SHARE`). Non-members receive `404 account_not_found`; Agents (`role = 0`) are restricted to `CatalogueController#{index,show}` and `CatalogueImagesController#show` (`owner: false`); Administrators (`role = 1`) are required for everything else (`owner: true`, else `403 owner_required`).
3. **Database Scoping & PostgreSQL `FORCE ROW LEVEL SECURITY` (`db/plugent/*.rb`):**
   - `REVOKE ALL ON SCHEMA plugent FROM PUBLIC` (`catalogue_schema_v1.rb:57`).
   - All **7** `plugent.*` tables have `ENABLE ROW LEVEL SECURITY` AND `FORCE ROW LEVEL SECURITY`.
   - Every policy evaluates `NULLIF(current_setting('plugent.account_id', true), '')::bigint` and `NULLIF(current_setting('plugent.actor_id', true), '')::bigint`, failing closed (`NULL` → denied) when unset.
   - `catalogue_items` (`SELECT`: `role IN (0,1)`, `INSERT`/`UPDATE`: `role = 1`, no `DELETE`); `catalogue_variants` & `catalogue_images` (`SELECT`: `role IN (0,1)` + non-archived parent; `FOR ALL`: `role = 1` + non-archived parent); `setup_profiles`, `business_settings`, `knowledge_entries` (`FOR ALL`: `role = 1` ONLY); `import_previews` (`FOR ALL`: `role = 1` AND `initiator_id = actor_id`, plus `import_maintenance` policy `TO CURRENT_USER USING (true)` for `SECURITY DEFINER` `plugent.trim_expired_imports()`).
4. **Redis Key Scoping:** Every Plugent Redis key is prefixed with `account_id`:
   - `plugent:test_chat:<account_id>:<actor_id>:<turn_id>` (+ `:payload:<hmac_digest>` in volatile photo Redis)
   - `plugent:assistant:conversation:<account_id>:<sha256(conversation_key)>`
   - `plugent:reply:{rate|spend|photo}:<account_id>:...`
   - `preview_session_id` is HMAC-signed over `[account_id, actor_id, session_key]`.

### Complete PostgreSQL `plugent.*` Schema & RLS Table Matrix (`VERIFIED IMPLEMENTATION`)
Extensions enabled in `PlugentBrain/db/schema.rb:15-19`: `pg_stat_statements`, `pg_trgm`, `pgcrypto`, `plpgsql`, `vector`. Also `public.accounts.plugent_catalogue_started` (`boolean, default: false, null: false`, `db/schema.rb:67`).

| Table (`plugent.*`) | Columns (Name: Type, Null, Default) | Indexes, Foreign Keys & Check Constraints | Forced RLS Policies (`ENABLE` + `FORCE RLS`) |
|---|---|---|---|
| `catalogue_items` | `id` bigint PK; `account_id` bigint NN; `kind` varchar(20) NN; `name` varchar(255) NN; `sku` varchar(80); `normalized_sku` varchar(240); `price_mode` varchar(10) NN; `price_bdt` numeric(12,2); `stock` int; `status` varchar(12) NN `'visible'`; `custom_fields` jsonb NN `{}`; `revision` int NN `1`; `description` text NN `''`; `category` varchar(100); `created_at`/`updated_at` | Indexes: `(account_id, id)` (duplicated by unique `catalogue_items_parent_key`), unique `(account_id, normalized_sku)` (no partial archived filter). FK: `account_id → public.accounts(id)`. Checks: `kind IN ('product','service')`, `status IN ('visible','hidden','archived')`, `stock IS NULL OR stock >= 0`, `fixed/quote` price rule. | `catalogue_read` (`SELECT`): `role IN (0,1)` + active account; `catalogue_create` (`INSERT`): `role = 1`; `catalogue_update` (`UPDATE`): `role = 1`; no `DELETE` policy. |
| `catalogue_variants` | `id` bigint PK; `account_id` bigint NN; `catalogue_item_id` bigint NN; `options` jsonb NN; `option_signature` varchar(64) NN; `price_bdt` numeric(12,2); `stock` int; `revision` int NN `1`; `created_at`/`updated_at` | Unique: `(account_id, catalogue_item_id, option_signature)`. Composite FK: `(account_id, catalogue_item_id) → catalogue_items(account_id, id)`. Checks: `price_bdt >= 0`, `stock >= 0`. | `member_read` (`SELECT`): `role IN (0,1)` + non-archived parent; `owner_write` (`ALL`): `role = 1` + non-archived parent. |
| `catalogue_images` | `id` uuid PK (`gen_random_uuid()`); `account_id` bigint NN; `catalogue_item_id` bigint NN; `bytes` bytea NN; `byte_count` int NN; `photo_embedding` `vector(512)`; `photo_embedding_version` varchar; `photo_embedding_digest` varchar; `created_at`/`updated_at` | Index: `(account_id, catalogue_item_id)` (**no HNSW/IVFFlat vector index**). Composite FK: `(account_id, catalogue_item_id) → catalogue_items`. Check: `byte_count = octet_length(bytes) AND byte_count BETWEEN 1 AND 5242880`. | `member_read` (`SELECT`): `role IN (0,1)` + non-archived parent; `owner_write` (`ALL`): `role = 1` + non-archived parent. *(Note: `phase1-runtime.sql:12` omits `UPDATE` grant to `gate1_runtime`!)* |
| `setup_profiles` | `id` bigint PK; `account_id` bigint NN; `template_key` varchar(20) NN; `step` int NN `1`; `completed` bool NN `false`; `revision` int NN `1`; `created_at`/`updated_at` | Unique index on `account_id`; FK `account_id → public.accounts(id)`. | `owner_access` (`ALL`): `role = 1` + active account. |
| `business_settings` | `id` bigint PK; `account_id` bigint NN; `language` varchar(8) NN `'en'`; `tone` varchar(20) NN `'friendly'`; `delivery_fee_bdt` numeric(12,2) NN `0`; `delivery_fee_inside_dhaka_bdt` numeric(12,2); `delivery_fee_outside_dhaka_bdt` numeric(12,2); `instructions` text NN `''`; `revision` int NN `1`; `assistant_enabled` bool NN `true`; `model_written_replies` bool NN `false`; `assistant_channel_overrides` jsonb NN `{}`; `created_at`/`updated_at` | Unique index on `account_id`; FK `account_id → public.accounts(id)`. No DB check constraints on fees/language/tone. | `owner_access` (`ALL`): `role = 1` + active account. |
| `knowledge_entries` | `id` bigint PK; `account_id` bigint NN; `kind` varchar(20) NN; `title` varchar(200) NN; `body` text NN; `active` bool NN `true`; `revision` int NN `1`; `private_entry` bool NN `false`; `timed_offer` bool NN `false`; `expires_at` timestamp; `category` varchar(100); `catalogue_item_id` bigint; `aliases` `text[]` NN `{}`; `created_at`/`updated_at` | Indexes: `(account_id, id)`, `(account_id, catalogue_item_id)`. FK: `account_id → public.accounts(id)` (**no FK on `catalogue_item_id`**). | `owner_access` (`ALL`): `role = 1` + active account. |
| `import_previews` | `id` uuid PK (`gen_random_uuid()`); `account_id` bigint NN; `initiator_id` bigint NN; `template_key` varchar(20) NN; `template_version` int NN; `file_digest` varchar(64) NN; `rows`/`accepted`/`notes` jsonb NN `[]`; `expires_at` timestamp NN; `payload_trimmed_at` timestamp; `replay_until` timestamp; `result` jsonb; `created_at`/`updated_at` | Index: `(account_id, initiator_id, expires_at)`. FKs: `account_id → public.accounts(id)`, `initiator_id → public.users(id) ON DELETE CASCADE`. | `owner_access` (`ALL`): `role = 1` + `initiator_id = actor_id` + active account; `import_maintenance` (`ALL TO CURRENT_USER USING (true)`) for `SECURITY DEFINER` `plugent.trim_expired_imports()`. |

### Verified Security Gaps & Cross-Tenant Risk Analysis
1. **Default Compose Stacks Run as Superuser, Bypassing All RLS (`CONFIRMED`):** `PlugentBrain/docker-compose.yaml:104`, `docker-compose.production.yaml:46`, and `docker-compose.test.yaml:51` connect as `POSTGRES_USER=postgres` (superuser), which bypasses `FORCE ROW LEVEL SECURITY`. Only `plan/gate-1/compose.yaml` + `restricted-runtime.sql` provisions `gate1_runtime` (`NOSUPERUSER NOBYPASSRLS`).
2. **`import_maintenance` Policy Bypass If Running as Migrator (`POTENTIAL RISK`):** `import_retention_v1.rb:5` grants the migration-time `CURRENT_USER` unrestricted `USING (true)` on `import_previews`.
3. **Can One Business's AI Access Another Business's Data?** Under a `NOSUPERUSER NOBYPASSRLS` runtime role (`gate1_runtime`), **NO** — PostgreSQL RLS, `ShopContext`, `Interpreter.valid_reference?`, and `account_id`-scoped Redis keys prevent cross-tenant reads. Under superuser `postgres` (default Compose), isolation falls back solely to application `where(account_id:)` filters.
4. **Pending-Deletion Bypass (`CONFIRMED`):** `TestChatController` and `KnowledgeController#suggestions` use `write: false`, bypassing `marked_for_deletion_at` enforcement and allowing LLM spend on pending-deletion accounts.
5. **Unauthenticated Internal Endpoints (`POTENTIAL RISK`):** `encoder.py` (:8090) and `preview-photos` Redis have no auth; rely purely on Docker internal network isolation.
6. **Future Unauthenticated Live Customer Channels (`CRITICAL ARCHITECTURAL BLOCKER`):**
   **The current owner-authenticated RLS + `ShopContext` architecture CANNOT securely support live customer message processing.** Incoming webhook jobs (`FacebookEventsJob`, `InstagramEventsJob`, `WhatsappEventsJob`, `EventDispatcherJob`) have no logged-in `User` (`Current.user = nil`, sender is a `Contact`). Yet `GroundedReply`, `Retrieval`, `PhotoMatches`, and `PreviewPolicy` all call `ShopContext.with(..., actor:, owner: true)`, and PostgreSQL RLS requires `plugent.actor_id` to match an active `account_users` administrator (`role = 1`). Impersonating an admin user would violate least privilege and break if that admin leaves; supporting live channels securely requires a dedicated non-user assistant DB role/context and read-only published-data RLS policies scoped strictly to `plugent.account_id` + `accounts.status = 0` + `status = 'visible'` / `active = true AND private_entry = false`.

---

## M. Feature Completion Matrix

| Capability | Actual implementation | Status | Limitations |
|---|---|---|---|
| **Product search** | Exact SKU (`normalized_sku`), whole-phrase `name`/`assistant_aliases` (`Retrieval#lexical_items`), 5-category search (`Retrieval#sales`), CLIP photo search (`PhotoMatches`). | **Partially implemented** | Only 5 hardcoded categories (`shirts/headphones/blenders/jackets/coats`); partial names fail; >50 lexical candidates abort; >1 text match fails; `stock: nil` excluded from `sales`; photo indexing fails under `phase1-runtime.sql`. |
| **Product details** | `CatalogueController#show` & `CatalogueDetails.vue` store/render `description` & `custom_fields`; AI `lookup` returns 1-line `"found a match"`. | **Partially implemented** (CRUD only) | AI never reads `description` or `custom_fields` (except aliases/colour); asking `material`/`leather`/`durability` hits hardcoded `:unknown_attribute`. |
| **Variant selection** | DB CRUD (`CatalogueVariantsController`), `Router` size/5-color regexes, `GroundedReply#select_variant`. | **Partially implemented** | Only 5 hardcoded colors (`black/white/navy/red/blue`) and `xs–xxl`; requires exact 1-variant match (partial options falsely return `item_option_unavailable`); no multi-turn narrowing. |
| **Stock checking** | `select_fact` reads `item.stock` or `variant.stock`; renders exact count or out-of-stock template. | **Partially implemented** | Requires single exact match; `stock: nil` returns unavailable; no order-driven stock decrement. |
| **Price lookup** | `select_fact` reads `item.price_bdt` / `variant.price_bdt` / `price_mode: 'quote'`, re-checks DB post-LLM. | **Implemented (bounded by retrieval)** | Exact BDT formatting and zero hallucination when item resolves, but drops context without pronouns (`"Dam koto?"`) and fails on multi-match names. |
| **Recommendations** | `budget` (`<= limit` in 1 of 5 categories), `cheaper` (same category as 1 anchor), `category_search` (≤5 sorted by price). | **Partially implemented** | Hardcoded to 5 categories & price sorting; cannot recommend by style, occasion, material, color+budget, or semantics. |
| **Product comparison** | `Retrieval#comparison_rows` compares 2 fixed-price in-stock items (2 SKUs, remembered pair, or 2 exact names) on price, stock, and price gap. | **Partially implemented** | Compares ONLY price & stock (never descriptions, materials, specs, or variants); fails on quote items, out-of-stock items, or >2 items. |
| **Delivery calculation** | Flat `delivery_fee_bdt` or inside/outside Dhaka fees via static 10-entry `config/plugent_delivery_zones.json`. | **Partially implemented** | Only 3 qualified inside entries (`Banani DNCC`, `Dhanmondi DSCC`, `Wari DSCC`) and 2 outside (`Rajshahi city`, `Chattogram/ctg`); fails on `"Dhakar baire"`, `"Uttara"`, `"Mirpur"`, `"Sylhet"`; not owner-configurable. |
| **FAQ and policy retrieval** | `KnowledgeEntry` CRUD + `KnowledgeDrafts` intake + `Retrieval#knowledge_facts` (`ILIKE`). | **Partially implemented** | Discards all matches if >1 entry matches; aborts if query >8 words; AND-matching fails paraphrases; `faq()` blocks `address`/phones/URLs/`৳`/`BDT`/`stock`/prices; `save_entry!` misclassifies `address`/`cost`/`offer`. |
| **Brand-specific communication** | `business_settings.tone` & `instructions` saved in DB; `ReplyTemplates.disclosure` inserts `account.name`. | **Not implemented** (beyond shop name) | `tone`, `instructions`, and `language` are never read by the AI or sent to the LLM. |
| **Conversation memory** | 4 tiny Redis keys (`item[:variant]`, `area`, `pair`, `zone_question`) + `waiting_for_human`. | **Partially implemented** | Zero transcript history; no partial option memory; drops product without pronouns (`eta`/`this`); never sent to LLM; lost on Redis restart. |
| **Tool calling** | None. | **Not implemented** | Zero LLM tool definitions, structured tool arguments, or tool-execution loop. |
| **Order creation** | None. | **Not implemented** | Zero order schema, confirmation flow, or stock decrement. |
| **Order lookup** | Regex routes `order_lookup` to static decline and `order_status` to handoff (`grounded_reply.rb:647-648`). | **Not implemented** | No order records exist. |
| **Discount negotiation** | `Retrieval#offer` reads `timed_offer` text notices; `"50% off"` / `"discount dile nibo"` routes to human handoff. | **Partially implemented** (read-only notices only) | No structured discounts, coupons, or negotiation bounds. |
| **Courier integration** | None (also out of SRS v1.3 scope `BL-04`). | **Not implemented** | Explicitly out of v1.3 scope. |
| **Human escalation** | Guard/router regexes + M058 emergency + 2nd unresolved zone set Redis `waiting_for_human`, suppress preview turns, show `TestChatHandoff.vue`. | **Partially implemented** (Test Chat only) | No live inbox assignment/notification, no takeover duration timer, no waiting queue UI, no return-to-AI control. |

---

## N. Confirmed Technical Problems

### Problem 1: Missing `UPDATE` Privilege Breaks Catalogue Photo Indexing Under Restricted Role
1. **Severity:** **Critical**
2. **Exact repository evidence:** `plan/gate-1/phase1-runtime.sql:12` executes `GRANT SELECT, INSERT, DELETE ON plugent.catalogue_images TO gate1_runtime;` (omitting `UPDATE`).
3. **File path & function:** `PlugentBrain/app/jobs/plugent/index_catalogue_photo_job.rb:27-28` (`Plugent::IndexCataloguePhotoJob#perform`) executes `image.update!(photo_embedding: vector, photo_embedding_version: ..., photo_embedding_digest: ...)`.
4. **Why problematic:** Under the mandated `gate1_runtime` DB role, every uploaded catalogue photo fails to persist its embedding with `PG::InsufficientPrivilege`.
5. **Realistic customer-facing failure scenario:** Shop owner uploads product photos; gallery displays them, yet every customer photo query returns `"I couldn't find a reliable match"` because `photo_embedding_version` stays `NULL`.
6. **Status:** **Confirmed.**
7. **Relevant documentation:** `docs/team/P2_PHOTO_LOCAL_RUN.md:11-14` documents a manual `GRANT UPDATE (...)` command, but `plan/gate-1/phase1-runtime.sql` was never updated.

### Problem 2: Fresh `db:migrate` Crashes on Duplicate Delivery-Zone Fee Columns
1. **Severity:** **Critical**
2. **Exact repository evidence:** `PlugentBrain/db/plugent/setup_schema_v1.rb:30-31` creates `delivery_fee_inside_dhaka_bdt` and `delivery_fee_outside_dhaka_bdt` (invoked by `20261208192616_create_plugent_setup.rb:5`), and `PlugentBrain/db/migrate/20261209094730_add_plugent_delivery_zone_fees.rb:5-8` adds the exact same two columns again.
3. **File path & function:** `PlugentSetupSchemaV1.create_settings` & `AddPlugentDeliveryZoneFees#change`.
4. **Why problematic:** Running `rails db:migrate` on an empty database fails with `PG::DuplicateColumn`.
5. **Realistic customer-facing failure scenario:** Fresh staging, CI, or production deployments running migrations crash before startup.
6. **Status:** **Confirmed.**
7. **Relevant documentation:** Overlooked in `HOW_TO_RUN.md` and `Deployment Guide`.

### Problem 3: Owner AI Instructions, Tone, Default Language, Product Descriptions & Custom Attributes Are Completely Ignored by the AI
1. **Severity:** **Critical**
2. **Exact repository evidence:** `Select-String` across all 24 files in `PlugentBrain/app/services/plugent/assistant/` confirms zero reads of `business_settings.{instructions,tone,language}`, `setup_profiles`, `catalogue_items.description`, or `custom_fields` (except `assistant_aliases` and `colour`); `grounded_reply.rb:722` hardcodes `return :unknown_attribute` for `recorded_attribute`.
3. **File path & function:** `Retrieval#catalogue_facts` (`retrieval.rb:178-188`), `Retrieval#delivery_facts` (`retrieval.rb:242-248`), `Router#call` (`router.rb:112`), `GroundedReply#select_fact` (`grounded_reply.rb:722`).
4. **Why problematic:** Business settings and product specs configured by owners (and promised by `Plugent::Templates` `sample_reply`) have zero effect on customer answers.
5. **Realistic customer-facing failure scenario:** Owner enters `material: "100% Cotton"` and store tone/instructions; buyer asks `"Material ki?"` → AI falsely claims `"The shop catalogue does not list that information."`
6. **Status:** **Confirmed.**
7. **Relevant documentation:** Contradicts SRS FR-03, FR-07, FR-11; overlooked in `STATUS.md` and `OPEN_ISSUES.md`.

### Problem 4: Broken Multi-Turn Follow-Up, Partial Variant Selection & Hardcoded 5-Category / 5-Color Routing
1. **Severity:** **Critical**
2. **Exact repository evidence:** `router.rb:51-65,94,177-188`, `grounded_reply.rb:767-776`, `conversation_state.rb:36-67`.
3. **File path & function:** `Router#call`, `Router#referential?`, `GroundedReply#select_variant`, `ConversationState#apply`.
4. **Why problematic:** Only 5 categories and 5 colors are recognized; bare follow-ups (`"Black."`, `"L."`, `"Dam koto?"`) drop `item_id`; matching >1 variant returns `nil` → falsely reports `"size or colour is not listed"`.
5. **Realistic customer-facing failure scenario:** The entire 6-turn Panjabi conversation in Section K fails on every turn.
6. **Status:** **Confirmed.**
7. **Relevant documentation:** Violates SRS FR-14, FR-17; exposed historically in `MESSY_V2_LOCKED.md` (0/5 Bangla), masked later by v2 dev tuning.

### Problem 5: Pilot-Only 10-Entry Delivery Zone JSON Fails on "Outside Dhaka" and Almost All Bangladeshi Areas
1. **Severity:** **High**
2. **Exact repository evidence:** `PlugentBrain/config/plugent_delivery_zones.json:1-124`, `router.rb:261-271`, `grounded_reply.rb:791-824`.
3. **File path & function:** `Router#mapped_area`, `GroundedReply#delivery`, `GroundedReply#delivery_zone`.
4. **Why problematic:** Only 5 zones resolve (`Banani DNCC`, `Dhanmondi DSCC`, `Wari DSCC`, `Rajshahi city`, `Chattogram/ctg`). `"Dhakar baire"`, `"Uttara"`, `"Mirpur"`, `"Sylhet"`, and unqualified `"Banani"` all fail to `:uncertain` and escalate to human on turn 2.
5. **Realistic customer-facing failure scenario:** Customer asks `"Dhakar baire delivery koto?"` → AI refuses to quote the saved `delivery_fee_outside_dhaka_bdt` and asks for area/thana, then hands off.
6. **Status:** **Confirmed.**
7. **Relevant documentation:** `OPEN_ISSUES.md:63` notes authoritative DNCC/DSCC mapping is open, overlooking `"Dhakar baire"` / `"outside Dhaka"` failure.

### Problem 6: Over-Aggressive FAQ Censorship & Save-Time Auto-Classification Break Real Shop Policies
1. **Severity:** **High**
2. **Exact repository evidence:** `grounded_reply.rb:778-789`, `knowledge_controller.rb:55-60`, `knowledge_text.rb:11-25`, `retrieval.rb:202-215`.
3. **File path & function:** `GroundedReply#faq`, `KnowledgeController#save_entry!`, `KnowledgeText.private?`, `Retrieval#title_and_body_matches`.
4. **Why problematic:** `save_entry!` auto-hides entries containing `address`/`road`/`house`/`cost`/`ঠিকানা` and auto-forces `timed_offer = true` (requiring `expires_at`, else `422`) on any occurrence of `offer`/`discount`. At read time, `faq()` discards multi-entry matches (`entries.one?`), aborts queries >8 words, and drops entries containing `address`, URLs, phones, `৳`/`BDT`/`TK`/`টাকা`, `stock`, or prices.
5. **Realistic customer-facing failure scenario:** Owner adds *"Showroom address: House 12, Banani. Free delivery over ৳2000. We do not offer returns on sale items."* Save fails with `422` (needs `expires_at`), auto-marks `private_entry = true`, and even if public is silently dropped by `faq()`.
6. **Status:** **Confirmed.**
7. **Relevant documentation:** Undocumented consequence of `open-question-validation.md`.

### Problem 7: Default Docker Compose Stacks Connect as Superuser `postgres`, Bypassing All Forced RLS
1. **Severity:** **High**
2. **Exact repository evidence:** `PlugentBrain/docker-compose.yaml:104`, `docker-compose.production.yaml:5,46`, `docker-compose.test.yaml:51` (`POSTGRES_USER=postgres`, empty password; `docker-compose.production.yaml` still uses upstream `image: chatwoot/chatwoot:latest`).
3. **File path & function:** Docker Compose service environment & image definitions.
4. **Why problematic:** PostgreSQL superusers bypass `FORCE ROW LEVEL SECURITY`; production compose deploys upstream Chatwoot instead of PlugentBrain.
5. **Realistic customer-facing failure scenario:** Standard `docker compose up` silently runs without database-level tenant isolation.
6. **Status:** **Confirmed.**
7. **Relevant documentation:** Only `plan/gate-1/compose.yaml` enforces `gate1_runtime`.

### Problem 8: `SchemaDumper` Silently Wipes 4 Newer Plugent Schema Helpers on Next `db:migrate`
1. **Severity:** **High**
2. **Exact repository evidence:** `PlugentBrain/config/initializers/monkey_patches/schema_dumper.rb:16-36` emits only 5 of 9 helpers, omitting `catalogue_photo_schema_v1`, `knowledge_publication_schema_v1`, `assistant_preferences_schema_v1`, and `knowledge_aliases_schema_v1` (which were hand-added to `db/schema.rb:1959-1968`).
3. **File path & function:** `ActiveRecord::ConnectionAdapters::PostgreSQL::SchemaDumper#trailer`.
4. **Why problematic:** Running any new migration regenerates `db/schema.rb` without those 4 helpers, erasing photo embeddings, assistant flags, knowledge publication columns, and aliases from `db:schema:load`.
5. **Realistic customer-facing failure scenario:** Fresh test/staging DB loaded from `db/schema.rb` crashes with `PG::UndefinedColumn`.
6. **Status:** **Confirmed.**
7. **Relevant documentation:** Undocumented.

### Problem 9: Disconnected "Enable Assistant" Checkbox in `TestChat.vue`
1. **Severity:** **High**
2. **Exact repository evidence:** `PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/TestChat.vue:29,98,164-166,311-317`.
3. **File path & function:** `TestChat.vue` (`const assistantEnabled = ref(true)`).
4. **Why problematic:** Purely client-side local toggle; never loads `business_settings.assistant_enabled` from `/settings` and never persists changes via `PATCH /settings`.
5. **Realistic customer-facing failure scenario:** Owner unchecks "Enable assistant" in Test Chat expecting the shop's AI to turn off, while DB remains `assistant_enabled: true`.
6. **Status:** **Confirmed.**
7. **Relevant documentation:** Misaligned with SRS FR-08; overlooked in `TEST_CHAT.md` and `PHASE2_LOCAL_AUDIT.md`.

### Problem 10: Live Channels Completely Unwired & Incompatible With Owner-Actor RLS
1. **Severity:** **High**
2. **Exact repository evidence:** Zero `Plugent::*` calls in Chatwoot webhook/channel/dispatcher code; `shop_context.rb:8-41` & `owner_tables_v1.rb:8-18` require `plugent.actor_id` matching an `account_users` admin.
3. **File path & function:** `Plugent::ShopContext.with`, `PlugentOwnerTablesV1.secure`.
4. **Why problematic:** Unauthenticated customer messages from Meta/Web Widget cannot query `plugent.*` tables under `gate1_runtime`.
5. **Realistic customer-facing failure scenario:** Live customer messages arrive in Chatwoot inbox with zero Plugent AI replies.
6. **Status:** **Confirmed.**
7. **Relevant documentation:** `plan/03-meta-inbox-handoff.md` defers live integration without addressing the `plugent.actor_id` RLS schema dependency.

### Problem 11: Zero Automated RSpec Coverage for Controllers, Models, Jobs, and PostgreSQL RLS
1. **Severity:** **High**
2. **Exact repository evidence:** All 15 Plugent RSpec files live in `spec/services/plugent/` and mock `ShopContext.with` / ActiveRecord / Retrieval. Zero specs exist for the 9 controllers, 7 models, 3 jobs, or PostgreSQL RLS.
3. **File path & function:** `PlugentBrain/spec/services/plugent/**/*_spec.rb`.
4. **Why problematic:** Critical DB/grant/controller/migration regressions (Problems #1, #2, #6, #8, #12–#14) pass CI completely undetected.
5. **Realistic customer-facing failure scenario:** Production outages and authorization regressions reach deployment unverified.
6. **Status:** **Confirmed.**
7. **Relevant documentation:** Violates `AGENTS.md` L68; masked by `STATUS.md` citing 103 unit specs.

### Problem 12: Latent `NoMethodError` in `BusinessSetting#assistant_flag`, Category Case Mismatch, Missing I18n Keys & Setup `completed` Reset
1. **Severity:** **Medium**
2. **Exact repository evidence:**
   - `business_setting.rb:7,13-17`: `assistant_flag('photo_matching', ch)` invokes `public_send('photo_matching')` → `NoMethodError` (no such column).
   - `knowledge_entry.rb:12,35` vs `catalogue_item.rb:10`: `KnowledgeEntry` lowercases `category`, `CatalogueItem` does not → `applicable_to(item)` misses mixed-case categories.
   - `base_controller.rb:56`: 5 raised error codes (`photo_encoder_unavailable`, `photo_storage_unavailable`, `request_conflict`, `turn_not_found`, `budget_unavailable`) are missing from `config/locales/en.yml:33-57` (and 14 missing from `bn.yml`).
   - `setup_controller.rb:50`: `body.fetch('completed', false)` resets `completed` to `false` on any step edit omitting `completed: true`.
3. **File path & function:** `BusinessSetting#assistant_flag`, `KnowledgeEntry.applicable_to`, `BaseController#render_plugent_error`, `SetupController#update`.
4. **Why problematic:** Runtime crash risk on future flag callers, silent category-policy lookup misses, raw `translation missing` API messages, and broken wizard completion state.
5. **Realistic customer-facing failure scenario:** Mixed-case category `"Clothing"` misses `"clothing"` policy; API errors leak raw i18n keys.
6. **Status:** **Confirmed.**
7. **Relevant documentation:** Undocumented.

### Problem 13: Unpooled `Redis.new` Per Instantiation, Account-Wide `FOR UPDATE` Lock on Photo Read, Pending-Deletion LLM Bypass & Archived SKU Lockout
1. **Severity:** **Medium**
2. **Exact repository evidence:**
   - `preview_turns.rb:30`, `conversation_state.rb:32`, `reply_budget.rb:24`, `preview_photo_payloads.rb:50` allocate unpooled `Redis.new` without closing.
   - `index_catalogue_photo_job.rb:14,37` acquires `FOR UPDATE` on `accounts` just to read image bytes.
   - `test_chat_controller.rb:47-54` & `knowledge_drafts.rb:20` use `write: false`, allowing LLM spend on `marked_for_deletion_at` accounts.
   - `catalogue_schema_v1.rb:40` & `catalogue_controller.rb:56` permanently lock archived SKUs (no partial `WHERE status <> 'archived'` index).
3. **File path & function:** Listed above.
4. **Why problematic:** Connection exhaustion under concurrency, unnecessary write contention, unauthorized LLM spend on deleting accounts, permanent SKU collisions.
5. **Realistic customer-facing failure scenario:** Under 50+ concurrent chats, Redis connections spike; owner cannot re-import an archived product's SKU.
6. **Status:** **Confirmed.**
7. **Relevant documentation:** Archived SKU retention is noted in `10-phase-1-system-design.md:66`; Redis pooling, lock contention, and deletion bypass are undocumented.

### Problem 14: Frontend RBAC Link Leak, Incomplete Bangla Locale, Generic Test Chat Errors & Broken Default Docker Build
1. **Severity:** **Medium / Low**
2. **Exact repository evidence:**
   - `Sidebar.vue:622-644`: `Plugent Setup` link is NOT gated by `isAdmin.value` (exposed to agents); `Test Chat` label hardcoded English; `Catalogue` `activeOn` misses `details` & `import`.
   - `routes/dashboard/plugent/bn.json`: missing 29 `PLUGENT_SETUP` keys and 9 `PLUGENT_TEST_CHAT` keys; `testChatHandoff.js:24-26` hardcodes English `'Would hand off'` for `safety_emergency`.
   - `TestChat.vue:153-154`: catch block hides all specific server errors (`photo_encoder_unavailable`, `invalid_image`) behind one generic string.
   - `CatalogueDetails.vue:54,98,168,558`: sends `category: ''` instead of `null`, stringifies numeric custom fields, doesn't clear file input after upload.
   - `docker/Dockerfile:160-161` fails `test -n "$PLUGENT_REVISION"` when `docker-compose.yaml:9` passes empty default `PLUGENT_REVISION: ${PLUGENT_REVISION:-}`.
3. **File path & function:** Listed above.
4. **Why problematic:** Confusing agent navigation, half-English Bangla dashboard, opaque photo errors, broken out-of-the-box `docker compose build`.
5. **Realistic customer-facing failure scenario:** Staff sees Setup link and hits 403/blank screen; owner uploading invalid photo gets generic `"Could not complete test reply"`.
6. **Status:** **Confirmed.**
7. **Relevant documentation:** Undocumented.

---

## O. Potential Architectural Risks

1. **Benchmark Overfitting & Exhausted Holdouts (`POTENTIAL RISK`):** Both text holdout sets (36-case v2 holdout: 28/36; 48-case fresh holdout: 42/48) have already been run, and `Router` includes hyper-specific eval patterns (`(?:fridge|refrigerator).{0,50}(?:leak|pani por)`, `50% off.{0,30}review` at `router.rb:74`). Unseen real Bangladeshi buyer queries (Messy v2 LOCKED: 7/20 = 33.3% equal-weight, **0/5 Bangla**) indicate high fragility outside synthetic test phrasings.
2. **LLM Provider Capacity, Reliability & Key Revocation (`POTENTIAL RISK`):** Gemini suffered 81/100 HTTP 429s, HTTP 503s, and >5s timeouts in prior runs (`P2-03_FOLLOWUP_REVIEW.md`, `provider-layer.md`). Groq's observed free quota (8,000 TPM / 1,000 RPD ≈ 10–11 replies/min) cannot satisfy SRS NFR-13's 50 concurrent chats (~50 RPM / ~36k TPM). Neither provider has verified paid tier/ZDR/privacy sign-off, and revocation of a previously chat-exposed Gemini test key remains unverified (`OPEN_ISSUES.md:54-65`).
3. **ARM64 Oracle Deployment Incompatibility (`POTENTIAL RISK`):** `Deployment Guide` targets Oracle Always Free Ampere A1 ARM64, whereas `fresh-evaluation.md:105,108` pinned `x86_64-linux-musl` `grpc 1.86.0` in `Gemfile.lock` after native build segfaults — untested on ARM64.
4. **PostgreSQL `bytea` Image Storage Scaling (`POTENTIAL RISK`):** Storing up to 4 × 5 MiB WebP photos per item inside `plugent.catalogue_images.bytes` inflates PG disk, WAL, shared buffers, and backup/restore times (`10-phase-1-system-design.md:103` estimates ~38 GiB for just 20 shops × 2,000 items).
5. **Account Deletion Deadlock & NFR-10 Compliance (`POTENTIAL RISK`):** Once `accounts.plugent_catalogue_started = true`, all Chatwoot account deletion paths (`AccountDeletionService`, `DeleteObjectJob`, `SuperAdmin::AccountsController#destroy`) permanently refuse deletion with no Plugent teardown/export mechanism implemented.
6. **Single-Threaded Photo Encoder Saturation (`POTENTIAL RISK`):** `docker/plugent-photo/encoder.py:119` uses single-threaded `http.server.HTTPServer`; concurrent multi-crop `/embed/query` requests (10–20 CPU ONNX passes each) will queue serially and trigger Ruby's 8-second `read_timeout` (`photo_encoder.rb:43`).
7. **Monolithic Coupling & 145 RuboCop Offenses (`POTENTIAL RISK`):** `grounded_reply.rb` (923 lines) and `router.rb` (273 lines) carry 145 documented RuboCop offenses (`STATUS.md:15`) and tightly intertwine guards, routing, retrieval, formatting, and state.

---

## P. Testing and Coverage

### Complete Test Inventory

#### 1. Plugent RSpec Suite (`PlugentBrain/spec/services/plugent/**/*_spec.rb` — 15 files, ~1,250 lines)
| File | Lines | What It Verifies | Mocks vs Real Dependencies |
|---|---:|---|---|
| `knowledge_drafts_spec.rb` | 77 | Pre-model private screening, order/excerpt preservation, non-persistence, 1 retry on merged facts, manual fallback, no retry on timeout. | All mocked (`User`, `Account`, `Gemini`, `ReplyBudget`, `PreviewPolicy`, `ShopContext.with`, `CatalogueItem`). |
| `knowledge_text_spec.rb` | 20 | Clause splitting, decimal preservation, multilingual private-data detection. | Pure unit. |
| `claim_numbers_spec.rb` | 12 | Bangla digits, `2k` suffix, EN/BN number words, ignoring SKU digits. | Pure unit. |
| `conversation_state_spec.rb` | 48 | 30-min TTL expiry on `preview:*` metadata/state vs persistent (`ttl == -1`) takeover on `inbox:*`. | **Real Redis** (`REDIS_URL`). |
| `grounded_reply_call_candidate_spec.rb` | 105 | 1-call compose, rejecting promises, `:interpret` FAQ, post-call price refresh, timeout fallback, single question, payment/takeover bypass. | DB/LLM/Budget/Retrieval mocked; **Real Redis** via `ConversationState.new`. |
| `grounded_reply_call_tailored_spec.rb` | 117 | Tailored comparison/multi-part Banglish, repair advice without LLM, offer check without LLM, topic gate, repeated frame rejection, `ProviderRouter`+`ProviderCircuit` failover. | DB/Budget/Retrieval/HTTP mocked; **Real Redis** + real `ProviderRouter`/`ProviderCircuit`. |
| `interpreter_spec.rb` | 103 | Multi-intent ordering, area reuse/override, variant follow-up, terminal handoffs, malformed/oversized/foreign-ID rejection before retrieval. | Pure unit + mocked DB/Budget/Retrieval & **Real Redis** on `GroundedReply` block. |
| `model_contract_spec.rb` | 20 | Rejecting unknown intents, arbitrary keys (`account_id`), unapproved FAQ topics, bad indices, malformed JSON. | Pure unit. |
| `phase2_follow_up_spec.rb` | 333 | 4 classes: `GroundedReply` (bookings, missed visit, staff handoff, M058 even on Redis failure, Savar 2-turn handoff, pair compare), `Router` (Bangla suffixes, corrections, budgets), `PhotoMatches` (SKU caption + sold-out refresh + quota fallback), `PreviewPolicy` (photo toggle, stale revision, kill switch). | DB/Budget/Retrieval/PhotoEncoder/Settings mocked; **Real Redis** (except 1 Redis-error mock). |
| `photo_colour_hint_spec.rb` | 27 | EN/BN/Banglish colour extraction, primary-before-accent, negation handling. | Pure unit. |
| `photo_encoder_spec.rb` | 58 | 512-dim vector + version check, timeout/bad-vector → `Unavailable`, `/query` ≤10 views, `/query/balanced`. | Mocked HTTP via WebMock. |
| `photo_warm_hue_spec.rb` | 31 | Tan vs burgundy conflict, brightness invariance, neutral gray/invalid bytes abstention. | **Real `libvips`** (`Vips::Image` WebP buffers). |
| `provider_adapter_spec.rb` | 88 | Shared `Gemini`/`Groq` examples: output/usage parsing, secret/body log redaction, `max_retries=0`, 429/503/timeout/truncation handling. | Mocked `Net::HTTP`; real `Logger` to `StringIO`. |
| `provider_router_spec.rb` | 91 | Fast 429/503 failover (<1s), no failover on timeout/slow error/invalid output, circuit breaker (3 fails → 30s cooldown → trial), env activation gating. | Fake Struct providers + fake clock + real `ProviderCircuit`. |
| `tailored_reply_spec.rb` | 36 | Accepting valid `{{F1}}`/`{{F2}}` framing + advice; rejecting altered amounts, false promises, omitted facts, unknown IDs. | Pure unit. |

- **Completely Untested in RSpec (ZERO specs):** All **9 Plugent controllers**, all **7 Plugent models**, all **3 Plugent jobs**, **PostgreSQL RLS**, **live channels**, and **16 of 34 Plugent service files** (`ShopContext`, `Retrieval`, `ReplyBudget`, `PreviewTurns`, `PreviewPhotoPayloads`, `KnowledgeTopics`, `ReplyTemplates`, `ProviderPrompts`, `CatalogueCsv`, `CatalogueFields`, `CatalogueImageBytes`, `CatalogueImport`, `Money`, `RequestError`, `Templates`, plus `ProviderCircuit` indirect only).

#### 2. Frontend Vitest (`PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/*.spec.js` — 3 files, 268 lines)
- `Catalogue.spec.js` (99L): Decimal string submission (`'650.00'`), stale-response discard on shop switch (`accountId` 1→2), agent RBAC UI hiding create/import. Mocks `useAccount`, `useAdmin`, `catalogueApi`.
- `knowledgeIntake.spec.js` (110L): Pure helpers (`proposeKnowledge`, `highlightKnowledge`, `reviewFlags`, `catalogueConflict`, `knowledgeFields`) + `KnowledgeIntake.vue` fallback UI & edited publish payload. Mocks `workspaceApi`, `usePlugentLocale`.
- `previewPolling.spec.js` (59L): 50-poll wait past 24s, abort on reset (`isCurrent() === false`), `PREVIEW_MAX_POLLS` bound, `failed` immediate return. Fake timers + stub `readTurn`.
- **Untested Vue files (ZERO specs):** `Setup.vue` (614L), `CatalogueDetails.vue` (609L), `TestChat.vue` (364L), `CatalogueImport.vue` (239L), `PhotoMatchCard.vue`, `TestChatHandoff.vue`, `testChatHandoff.js`, `usePlugentLocale.js`, `routes.js`, `catalogueApi.js`, `workspaceApi.js`.

#### 3. Standalone Acceptance, Modified Upstream Specs & Manual Probe Scripts
- `plan/phase-2-acceptance/test_preflight.py` (59L): 5 Python `unittest` cases validating `preflight.py` JSON receipt checks in-memory (no Docker/DB/Redis).
- `plan/evidence/phase2-answer-quality/runners/verify-preview.spec.cjs` (108L): 7 `node:test` cases verifying `verify-preview.cjs` against a mock HTTP server (`Retry-After`, caption-free enforcement, 240-case balance, fail exit codes).
- 8 modified upstream RSpec files (`schedule_spec`, `onboarding_controller_spec`, `check_new_versions_job_spec`, `trigger_daily_scheduled_items_job_spec`, `chatwoot_hub_spec`, `config_loader_spec`, `confirmation_instructions_spec`, `website_branding_service_spec`) + 4 Playwright specs (branding/offline fixes only — **0 Plugent Playwright E2E specs**).
- Manual staging probe scripts (NOT in RSpec/Vitest/CI; require pre-provisioned Docker DBs): 15 scripts in `PlugentBrain/script/plugent_*.rb`/`.cjs` (`plugent_p205_browser.cjs`, `plugent_p203_{probe,review,m058,messy_v2,latency}.rb`, `plugent_open_question_probe.rb`, `plugent_owner_drafts_probe.rb`, `plugent_quality_{policy,publication,intake,comparison}_probe.rb`, `plugent_tailored_comparison.rb`, `plugent_{gemini,provider}_quality_smoke.rb`) + 19 scripts/wrappers in `plan/evidence/phase2-answer-quality/runners/*` (`verify-preview.cjs`, `fresh-evaluation.rb`, `summarize-fresh-evaluation.cjs`, `draft-intake-smoke.rb`, `fallback-*.rb`, 8 PowerShell wrappers) + `knowledge-intake-browser/walkthrough.cjs`. *(Note: even across all manual scripts, `SetupController`, `CatalogueImportsController`, `CatalogueVariantsController`, `CatalogueImagesController`, `IndexCataloguePhotoJob`, and `TrimImportPreviewsJob` have zero test coverage.)*

### Non-Destructive Tests Executed During This Audit
- **Local runtime check:** Windows host has `node` and `python 3.13`, but **no native `ruby`, `bundle`, `pnpm`, or `PlugentBrain/node_modules`**, and the Docker Desktop Linux engine daemon is not running (`docker ps` failed on `//./pipe/dockerDesktopLinuxEngine`). Thus **RSpec and Vitest could not be run locally** without starting Docker or installing dependencies (outside read-only scope).
- **Executed & verified commands:**
  1. `python -m unittest discover -s d:\Projects\plugent\plan\phase-2-acceptance -p "test_*.py" -v`
     → **`Ran 5 tests in 0.000s — OK`** (all 5 passed; temporary `__pycache__` removed afterward).
  2. `node --test d:\Projects\plugent\plan\evidence\phase2-answer-quality\runners\verify-preview.spec.cjs`
     → **`tests 7, pass 7, fail 0 (duration_ms 8290.662)`** (all 7 passed).

---

## Q. Performance and Operational Assessment

1. **LLM Calls, Timeouts & Token Usage:** Bounded to 0 (default) or ≤1 call/turn, 3,000-byte input cap, 256 (Gemini) / 512 (Groq) output cap (`768`/`1500` for `:drafts`), 5-second absolute deadline, 0 HTTP retries, max 1 fast failover (within 1s on 429/503). Local path runs in ~13–27 ms; LLM-enabled path ~500–3,200 ms, though Gemini repeatedly exceeded the 5s deadline in benchmarks (up to 11.27s).
2. **Database Query Patterns & Disk I/O:**
   - `config/plugent_delivery_zones.json` is read from disk and `JSON.parse`d on every delivery route/check (`router.rb:262`, `grounded_reply.rb:813`).
   - `Retrieval#catalogue_facts` (`retrieval.rb:180`) runs an N+1 query for variants per matched item.
   - `Retrieval#lexical_items` & `title_and_body_matches` execute leading-wildcard `ILIKE '%word%'` queries with no `pg_trgm` GIN index on `plugent.*` tables.
   - `GroundedReply` re-runs the entire `resolve(route, language)` DB query set a second time after any LLM call (`grounded_reply.rb:365,424,626`).
   - `PhotoMatches` executes up to 10 (or 20 with `/balanced`) sequential `pgvector` cosine scans per query without an HNSW/IVFFlat index, plus N+1 `pick(:bytes)` reads for `PhotoWarmHue` (`photo_matches.rb:99,131`).
   - `ShopContext.resolve_account` (`shop_context.rb:28`) acquires `FOR UPDATE` on the shop's `accounts` row for every write (and needlessly on `IndexCataloguePhotoJob`'s read step), serializing all concurrent writes per shop.
3. **Redis Usage:** `PreviewTurns`, `ConversationState`, `ReplyBudget`, and `PreviewPhotoPayloads` instantiate fresh unpooled `Redis.new` connections per object without calling `.close`. Under concurrent Puma + Sidekiq traffic, this risks connection churn and hitting Redis `maxclients`.
4. **Background Jobs & Polling:** `PreviewTurnJob` and `IndexCataloguePhotoJob` share the default Sidekiq queue; `TrimImportPreviewsJob` runs hourly (`15 * * * *`) with a global cap of 100 expired + 100 old rows/hour. `TestChat.vue` polls `GET test_chat/turns/:id` every `500 ms` up to 90 times (each poll opens a PostgreSQL transaction via `with_shop`).
5. **Single-Threaded Photo Encoder:** `encoder.py` runs synchronous `HTTPServer` on CPU ONNX; concurrent queries block behind 10–20 sequential ViT-B/32 passes.
6. **Per-Process Circuit Breaker & Rate Limits:** `ProviderRouter::CIRCUIT` is process-local (`Mutex`), not shared across Sidekiq/Puma workers. Limits: `5` preview turns/min/customer (`ReplyBudget::PREVIEW_TURNS_PER_MINUTE`), `5,000,000` micro-BDT (৳5)/shop/day model cap, `100` photo attempts/shop/day (Asia/Dhaka).

---

## R. Missing or Incomplete Implementations

1. **Genuine Agentic AI Loop & Tool Calling:** No LLM tool definitions, structured tool arguments, multi-step tool loop, or LLM reasoning over raw catalogue/knowledge data.
2. **Real Conversation Memory:** No persisted turn transcripts, no partial attribute/slot state, no pronoun-free context continuity.
3. **Business Personality & Full Catalogue Context Injection:** `business_settings.{instructions,tone,language}`, `catalogue_items.description`, and `catalogue_items.custom_fields` are completely unwired from the AI.
4. **Text Semantic / Hybrid Search (RAG or FTS):** No text embeddings, no `pg_trgm`/`tsvector` search, no open-category or fuzzy product/policy retrieval.
5. **Live Messaging Channels (Phase 3):** Zero Facebook Messenger, Instagram, WhatsApp, or Web Widget integration; no non-user customer runtime context/RLS policy.
6. **Human Takeover Lifecycle & Waiting Queue (Phase 3):** No timed takeover expiry, no inbox notification/badge, no waiting queue SLA alerts, no return-to-AI flow.
7. **Orders, Service Bookings, Receipts & Atomic Stock Decrement (Phase 4):** Zero tables, models, confirmation workflows, inventory decrements, status logs, or bilingual PDF/image receipts.
8. **Full Delivery Zone Coverage & Owner Zone Management:** Only 10 hardcoded pilot entries; no full Bangladesh/Dhaka mapping or owner configuration.
9. **Production Deployment Readiness & Formal Sign-Offs:** `docker-compose.production.yaml` still deploys upstream Chatwoot; `phase1-runtime.sql` omits photo `UPDATE`; fresh `db:migrate` fails; all 4 `API-DB-SIGNOFF.md` approvals and all 5 `phase-2-acceptance/SIGNOFF.md` gates remain **PENDING**.
10. **Automated DB/API/E2E Test Coverage:** Zero RSpec coverage for Plugent controllers, models, jobs, RLS, or live channels; zero Plugent Playwright E2E specs.

---

## S. Most Important Findings

1. **By architectural design, the current AI cannot behave like a genuine online sales assistant.** In order to guarantee zero fabricated numbers, the system was constrained into a rigid regex router + hardcoded template engine where the LLM (off by default) receives no conversation history, no shop instructions/tone, no product descriptions/attributes, and no tools, and is barred from writing free-form replies. Consequently, an ordinary 6-turn Bangladeshi Panjabi buying conversation fails on **6 out of 6 turns**.
2. **Owner configuration creates a misleading illusion of control.** Owners can save AI instructions, brand tone, default language, product descriptions, template specifications (`material`, `ram_gb`, `warranty_months`, `allergens`), and toggle "Enable assistant" in Test Chat — yet **none of these control the assistant's actual responses**.
3. **Knowledge retrieval actively breaks normal shop policies.** Real FAQs/policies containing a showroom address, phone number, URL, Taka figure, or the word `offer`/`discount` are auto-hidden on save, rejected with `422`, or silently dropped at read time, and matching more than one policy entry produces no answer.
4. **Live Meta channels cannot simply attach to the existing backend.** Beyond zero live-channel wiring today, the PostgreSQL `FORCE ROW LEVEL SECURITY` policies and `Plugent::ShopContext` hard-require an authenticated human administrator `User` (`plugent.actor_id`), which does not exist during incoming customer webhooks.
5. **Multiple high-impact DB/infra bugs exist right now in `dev`:** Fresh `db:migrate` fails on duplicate delivery-fee columns, `schema_dumper.rb` will erase 4 schema helpers on the next migration, `phase1-runtime.sql` breaks `IndexCataloguePhotoJob` under `gate1_runtime`, and default `docker-compose*.yaml` stacks bypass RLS as `postgres` superuser.
6. **Passing synthetic evals mask structural brittleness and test blind spots.** High scores on tuned eval sets (152/152 ordinary, 55/55 dev v2) rely on hardcoded lists (5 categories, 5 colors, 10 delivery zones) and eval-specific regexes, while unseen messy Bangla failed (0/5 in Messy v2 LOCKED), both text holdouts are spent, all formal Phase 1 & Phase 2 sign-offs remain pending, and zero RSpec tests verify controllers, models, jobs, or RLS.

---

## T. Complete File and Function Reference

### Backend — Controllers & Routing
- `PlugentBrain/config/routes.rb:58-77` — `/api/v1/accounts/:account_id/plugent/*` API routes
- `PlugentBrain/app/controllers/api/v1/accounts/plugent/base_controller.rb:1-78` — `BaseController` (`#require_dashboard_user`, `#with_shop`, `#request_body`, `#check_revision!`, `#render_plugent_error`)
- `PlugentBrain/app/controllers/api/v1/accounts/plugent/test_chat_controller.rb:1-55` — `TestChatController` (`#create`, `#show`, `#destroy`, `#usage`)
- `PlugentBrain/app/controllers/api/v1/accounts/plugent/settings_controller.rb:1-67` — `SettingsController` (`#show`, `#update`, `#record_for`)
- `PlugentBrain/app/controllers/api/v1/accounts/plugent/setup_controller.rb:1-72` — `SetupController` (`#show`, `#templates`, `#update`)
- `PlugentBrain/app/controllers/api/v1/accounts/plugent/knowledge_controller.rb:1-102` — `KnowledgeController` (`#index`, `#suggestions`, `#create`, `#update`, `#save_entry!`)
- `PlugentBrain/app/controllers/api/v1/accounts/plugent/catalogue_controller.rb:1-104` — `CatalogueController` (`#index`, `#show`, `#create`, `#update`, `#destroy`)
- `PlugentBrain/app/controllers/api/v1/accounts/plugent/catalogue_variants_controller.rb:1-58` — `CatalogueVariantsController`
- `PlugentBrain/app/controllers/api/v1/accounts/plugent/catalogue_images_controller.rb:1-49` — `CatalogueImagesController`
- `PlugentBrain/app/controllers/api/v1/accounts/plugent/catalogue_imports_controller.rb:1-47` — `CatalogueImportsController`

### Backend — AI Assistant Engine (`PlugentBrain/app/services/plugent/assistant/`)
- `grounded_reply.rb:1-923` — `GroundedReply` (`#call`, `#guard`, `#resolve`, `#select_fact`, `#select_variant`, `#faq`, `#delivery`, `#delivery_zone`, `#interpret_candidate`, `#compose_candidate`, `#tailor_candidate`, `#generate`, `#finish_fact`, `#complete`)
- `router.rb:1-273` — `Router` (`#language_for`, `#call`, `#normalize`, `#referential?`, `#variant_follow_up?`, `#compound_routes`, `#sales_route`, `#mapped_area`)
- `interpreter.rb:1-219` — `Interpreter` (`.call`, `.valid_actions?`, `.human_requested?`, `.payment_proof?`, `.with_confirmed_variant`)
- `retrieval.rb:1-259` — `Retrieval` (`#call`, `#sales`, `#offer`, `#matching_items`, `#lexical_items`, `#matching_names`, `#catalogue_facts`, `#knowledge_facts`, `#title_and_body_matches`, `#delivery_facts`)
- `conversation_state.rb:1-74` — `ConversationState` (`#apply`, `#waiting_reason`, `#first_zone_question?`, `#clear_zone_question`, `#remembered_context`)
- `tailored_reply.rb:1-167` — `TailoredReply` (`#request`, `#render`, `#render_clause`, `#valid_prose?`, `#local_advice`, `#unconfirmed_offer`)
- `model_contract.rb:1-42` — `ModelContract` (`.interpret`, `.compose`)
- `provider_prompts.rb:1-72` — `ProviderPrompts` (`PROMPTS`, `#schema_for`)
- `provider_router.rb:1-92` — `ProviderRouter` (`.configured`, `#call`, `#fast_rejection?`)
- `provider_adapter.rb:1-123` — `ProviderAdapter` (`#call`, `#generate`, `#exchange`, `#validate_output`)
- `provider_circuit.rb:1-40` — `ProviderCircuit` (`#admit`, `#record`)
- `gemini.rb:1-55` — `Gemini` (`#build_request`, `#payload`, `#parse`, `#complete_text`)
- `groq.rb:1-91` — `Groq` (`#build_request`, `#payload`, `#response_schema`, `#parse`, `#structured_content`)
- `preview_turns.rb:1-136` — `PreviewTurns` (`#create`, `#show`, `#claim`, `#complete`, `#cancel`, `#take_photo`)
- `preview_policy.rb:1-47` — `PreviewPolicy` (`.load`, `.for_shop`, `#eligible?`, `#present`, `#photo_enabled?`, `#model_enabled?`)
- `preview_photo_payloads.rb:1-53` — `PreviewPhotoPayloads` (`#set`, `#take`, `#delete`, `#same_queue_server?`)
- `reply_budget.rb:1-71` — `ReplyBudget` (`#rate`, `#reserve`, `#reserve_photo`, `#usage`)
- `reply_templates.rb:1-130` — `ReplyTemplates` (`WORDS`, `.item_reply`, `.delivery`, `.disclosure`, `.next_step`, `.missing`)
- `knowledge_topics.rb:1-45` — `KnowledgeTopics` (`.matches_topic?`, `.relevant?`, `.offer?`, `.same_offer_subject?`)
- `claim_numbers.rb:1-62` — `ClaimNumbers` (`.call`)
- `photo_matches.rb:1-187` — `PhotoMatches` (`#call`, `#refresh`, `#direct_cards`, `#ranked_cards`, `#nearest_references`, `#eligible_cards`, `#card`, `#eligible_variant`)
- `photo_encoder.rb:1-63` — `PhotoEncoder` (`.configured?`, `#call`, `#query`)
- `photo_colour_hint.rb:1-43` — `PhotoColourHint` (`.from_caption`, `.from_catalogue`)
- `photo_warm_hue.rb:1-40` — `PhotoWarmHue` (`.measure`, `.conflict?`)

### Backend — Domain Services, Models, Jobs, Schema & Config
- Services (`PlugentBrain/app/services/plugent/`): `shop_context.rb:1-50`, `knowledge_drafts.rb:1-159`, `knowledge_text.rb:1-54`, `catalogue_import.rb:1-93`, `catalogue_csv.rb:1-138`, `catalogue_fields.rb:1-43`, `catalogue_image_bytes.rb:1-53`, `templates.rb:1-41`, `money.rb:1-14`, `request_error.rb:1-12`
- Models (`PlugentBrain/app/models/plugent/`): `business_setting.rb:1-37`, `catalogue_item.rb:1-27`, `catalogue_variant.rb:1-30`, `catalogue_image.rb:1-10`, `knowledge_entry.rb:1-51`, `setup_profile.rb:1-9`, `import_preview.rb:1-8`
- Jobs (`PlugentBrain/app/jobs/plugent/`): `preview_turn_job.rb:1-53`, `index_catalogue_photo_job.rb:1-40`, `trim_import_previews_job.rb:1-12`
- Schema & Migrations: `PlugentBrain/db/plugent/{owner_tables_v1,catalogue_schema_v1,setup_schema_v1,import_schema_v1,catalogue_details_schema_v1,import_retention_v1,catalogue_photo_schema_v1,knowledge_publication_schema_v1,assistant_preferences_schema_v1,knowledge_aliases_schema_v1}.rb`, `PlugentBrain/db/migrate/20261208*` through `20261210*`, `PlugentBrain/db/schema.rb:15-19,67,1951-1968`, `PlugentBrain/config/initializers/monkey_patches/schema_dumper.rb:1-51`
- Config & SQL Grants: `PlugentBrain/config/plugent_delivery_zones.json:1-124`, `PlugentBrain/config/schedule.yml:28-32`, `PlugentBrain/config/initializers/filter_parameter_logging.rb:10`, `PlugentBrain/config/installation_config.yml`, `plan/gate-1/restricted-runtime.sql`, `plan/gate-1/phase1-runtime.sql:1-17`

### Frontend, Photo Service, Upstream Modifications & Tests
- Frontend (`PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/`): `routes.js`, `TestChat.vue:1-364`, `TestChatHandoff.vue`, `testChatHandoff.js`, `PhotoMatchCard.vue`, `previewPolling.js`, `Setup.vue`, `KnowledgeIntake.vue`, `knowledgeIntake.js`, `Catalogue.vue`, `CatalogueDetails.vue`, `CatalogueImport.vue`, `usePlugentLocale.js`, `catalogueApi.js`, `workspaceApi.js`, `bn.json`; `Sidebar.vue:622-644`; `dashboard.routes.js:2-8,38-42`
- Photo Encoder & Docker: `PlugentBrain/docker/plugent-photo/{Dockerfile,encoder.py,compose.local.yaml}`, `PlugentBrain/docker/Dockerfile:110,143,160-161`, `PlugentBrain/docker-compose*.yaml`, `plan/gate-1/compose.yaml`
- Modified Upstream Chatwoot Files: `account_deletion_service.rb:12-22`, `delete_object_job.rb:6-27`, `super_admin/accounts_controller.rb:75-78`, `branding_enrichment_job.rb:5`, `avatar_from_gravatar_job.rb:5`, `avatarable.rb:22`, `check_new_versions_job.rb:1-8`, `trigger_daily_scheduled_items_job.rb:4-9`, `push_notification_service.rb:9-109`, `push_test_service.rb:48-85`, `chatwoot_hub.rb:1-19`, `onboarding_controller.rb:25-31`
- Upstream Live Channel Convergence Points: `app/models/message.rb:395-473`, `app/dispatchers/dispatcher.rb:15-18`, `app/dispatchers/async_dispatcher.rb:11-24`, `app/jobs/send_reply_job.rb:18-40`, `app/builders/messages/{facebook/message_builder,instagram/base_message_builder}.rb`, `app/services/whatsapp/incoming_message_base_service.rb:93-98`, `app/listeners/agent_bot_listener.rb`
- Tests: `PlugentBrain/spec/services/plugent/**/*_spec.rb` (15 files), `PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/*.spec.js` (3 files), `plan/phase-2-acceptance/{preflight.py,test_preflight.py}`, `plan/evidence/phase2-answer-quality/runners/verify-preview{.cjs,.spec.cjs}`
