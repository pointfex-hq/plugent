# Source ও Codebase Review

> **Source review baseline.** [Current team status](../docs/team/STATUS.md#start-here) · [Remaining Phase 2 plan](phase-2-remaining.md) · [Open issues](../docs/team/OPEN_ISSUES.md)

**Requirements baseline:** [Plugent Main SRS by Team Pointfex](<Plugent Main SRS by Team Pointfex.md>). Check in-scope SRS IDs and acceptance evidence before marking a phase, MVP or handoff complete.

## Current review baseline

The checked-in PlugentBrain fork is the candidate. Read the [current clean run](gate-1/GO-NO-GO.md) and [working SRS changes](09-requirements-traceability.md) before using this historical audit.

## সরবরাহ করা কথোপকথন

Shared link sign-in screen দেখিয়েছে। ব্যবহারকারীর দেওয়া পেস্ট করা পূর্ণ লেখা সরাসরি পড়া হয়েছে। ওই লেখায় Chatwoot-এর Rails application ও Vue dashboard-এই Plugent module বসানোর প্রস্তাব। একটি Chatwoot Account একটি ব্যবসা হবে। মূল sequence হলো business data → dashboard AI → live channels → orders। প্রথম engineering proof হলো দুই account-এর isolation সহ একটি product save ও list করা। সরাসরি [shared chat](https://chatgpt.com/share/e/6b15af6d-5ce0-8003-bf32-23563456e46e) ঠিকানা reference হিসেবে আছে।

Codex-এর মাধ্যমে পাওয়া সংশ্লিষ্ট “Chatwoot কাজের পরিকল্পনা” chat-এর response preview ২০,০০০ অক্ষরে কাটা ছিল। সেখানে FastAPI template, Supabase ও separate Chatwoot CE service-এর “Path 3” আছে। ওই chat-এর সংযুক্ত Path 3 Markdown পূর্ণ পড়া হয়েছে। এটি পৃথক architecture। এর auto-provisioning, Platform token, separate DB, FastAPI webhook ও SSO লিংক সরবরাহ করা মূল chat-এর single-fork approach-এ দরকার হয় না। Workflow-এর user-visible উদ্দেশ্য মিলিয়ে নেওয়া হয়েছে।

## Phase 1 Word plan

Plugent Phase 1 Team Execution Plan-এর ২০ section, tables ও appendices পড়া হয়েছে। §1–2 product direction, চার MVP ও কোনও virtual try-on নেই। §7–9 catalogue/knowledge, Bangla CSV, BDT, tenant controls ও UI। §11–15 role allocation, four waves, Git/QA। §20 হলো দুই business demo, handover ও release tag।

Word plan-এর §3–7-এ Chatty primary, FastAPI fallback এবং Supabase JWT/RLS আছে। সরবরাহ করা chat এই setup বদলে native Chatwoot account/policy নিয়েছে। Security outcome একই থাকবে, implementation ও test evidence Rails stack অনুযায়ী হবে। Formal SRS v1.2 আলাদা input হিসেবে পাওয়া যায়নি। Path 3-এর FR/TC IDs পূর্ণ SRS traceability হিসেবে ধরে নেওয়া হয়নি। Document বা transcript-এর commands, credential creation ও release instructions ভবিষ্যৎ team work-এর প্রস্তাব।

## Chatwoot repository baseline

Local checkout `chatwoot/`-এ clean `develop`, commit `c9204f1e8481c1b4268f26751048e1e8c897b675`। Release candidate `v4.20.3`-এর commit `bd8fd880b44165deb1e44b1e832764747929e88b`। একই tag থেকে critical source paths পরীক্ষা করা হয়েছে। ৪৮ ঘণ্টার gate-এ A exact release ও deployment choice pin করবেন। Source presence, upstream tests এবং runtime ফল আলাদা evidence। এই review-তে app boot, upstream suite, provider বা pilot test চালানো হয়নি। [Chatwoot v4.20.3 release](https://github.com/chatwoot/chatwoot/releases/tag/v4.20.3)

| Area | Source evidence | Plugent treatment |
| --- | --- | --- |
| Runtime ও health | `.ruby-version` Ruby 3.4.13, `.nvmrc` Node 24.22.1, `package.json` pnpm 10.2.0, `Procfile.dev`, `docker-compose.production.yaml`, `config/routes.rb`, `app/controllers/health_controller.rb` | **Reuse।** Rails/Vue/Vite, PostgreSQL 16 + pgvector, Redis ও Sidekiq। `/health` HTTP liveness। DB/worker smoke আলাদা। |
| Accounts ও roles | `app/models/account.rb`, `app/models/account_user.rb`, `app/controllers/concerns/ensure_current_account_helper.rb`, `app/controllers/api/v1/accounts/base_controller.rb`, `app/policies/account_policy.rb`, `db/schema.rb` | **Reuse/extend।** Existing signup/session, Account, Administrator/Agent এবং role association। Plugent Owner invariants এবং catalogue/knowledge/order policies নতুন। |
| Dashboard ও Inbox | `app/javascript/dashboard/routes/dashboard/{onboarding,inbox,conversation,settings}/`, `app/javascript/dashboard/api/`, `app/controllers/api/v1/accounts/conversations_controller.rb`, `app/policies/conversation_policy.rb` | **Reuse/extend।** Native navigation, clients, contacts, history, collaboration ও assignments। Plugent-এর wizard/catalogue/Test Chat/orders নতুন Vue screens এবং Rails endpoints। |
| Storage | `config/storage.yml`, `.env.example`, `app/models/attachment.rb` | **Reuse/extend।** Active Storage infrastructure। New catalogue media authorization, short-lived delivery, direct blob route behavior এবং tenant mismatch test প্রয়োজন। |
| CSV | `app/controllers/api/v1/accounts/data_imports_controller.rb`, `app/services/data_imports/csv/`, `app/jobs/data_imports/csv/`, `app/services/data_imports/csv/rejected_rows_exporter.rb` | **Reference।** Contacts/other records-এর import machinery আছে। Product schema, Bangla template, preview/confirm, product validation এবং duplicate policy Plugent-এর কাজ। |
| Knowledge ও AI | `app/models/portal.rb`, `app/models/article.rb`, `app/controllers/api/v1/accounts/articles_controller.rb`, public portal routes, `config/features.yml`, `enterprise/app/` | **Build private knowledge and assistant।** Portal publication access আলাদা। Captain, custom roles ও white-label flags edition-dependent। Core AgentBot integration seam আছে। |
| Meta ও message delivery | `config/routes.rb`, `app/controllers/webhooks/{whatsapp,instagram}_controller.rb`, `app/jobs/webhooks/`, `app/services/{whatsapp,facebook,instagram}/`, `app/javascript/dashboard/routes/dashboard/settings/inbox/channels/` | **Reuse/configure/test।** Native official channel code আছে। OAuth, webhooks, secure asset mapping, staging app review ও actual send/receive Phase 3। WhatsApp Embedded Signup release config flag/settings যাচাই। |
| Bot ও handoff | `app/listeners/agent_bot_listener.rb`, `app/jobs/agent_bots/webhook_job.rb`, `lib/webhooks/trigger.rb`, AgentBot account routes ও `spec/jobs/agent_bots/webhook_job_spec.rb` | **Extend।** Native assignment/status ও bot events ব্যবহারযোগ্য। Active inbox bot থাকলে assignment alone events থামায় না। Pause state/version এবং send boundary-তে guard লাগবে। |
| Orders এবং analytics | `app/controllers/api/v1/accounts/integrations/shopify_controller.rb`, `config/routes.rb` Shopify/report namespaces, `app/services/shopify/` | **Build।** Shopify customer-এর order lookup এবং native support reports আছে। Plugent inventory, COD/booking, idempotency, receipts ও revenue metrics তৈরি ও যাচাই করতে হবে। |
| Verification | `spec/controllers/api/v1/accounts/`, `spec/controllers/webhooks/`, `.github/workflows/run_foss_spec.yml`, `tests/playwright/`, `AGENTS.md` | **Reuse।** RSpec, Vitest এবং Playwright setup। Plugent flows, cross-account failures ও browser demos যুক্ত করুন। |

### Release ও external constraints

- Repo root license core-এর applicable code MIT শর্তে দেয়। `enterprise/` আলাদা terms এবং third-party notices প্রযোজ্য। FOSS build workflow Enterprise source সরায়। Official CE image registry metadata SHA256 digest `eda5a2836db540b421d9f6ab16b89d6d7efe60e8ebf9e8c7331cc13190a29013`-এ `v4.20.3-ce` resolve করেছে। Official image unmodified smoke-এর reference। Fork-এর features চালাতে matching custom CE build প্রকাশ করতে হবে। [Root license](https://github.com/chatwoot/chatwoot/blob/v4.20.3/LICENSE), [Enterprise license](https://github.com/chatwoot/chatwoot/blob/v4.20.3/enterprise/LICENSE), [CE build workflow](https://github.com/chatwoot/chatwoot/blob/v4.20.3/.github/workflows/publish_foss_docker.yml)
- AgentBot HTTP বেছে নিলে release-এ secret থাকলে `X-Chatwoot-Timestamp`, `X-Chatwoot-Signature` এবং delivery ID set হয়। Default timeout ৫ সেকেন্ড, configuration দিয়ে বদলায়। Release-এর 429/500 AgentBot retries সীমিত। Platform AgentBot create response token দেয়, signing secret দেখায় না। Account admin bot secret flow যাচাই করতে হবে। Same Rails process integration-এ এই extra HTTP path দরকার হয় না। [Webhook trigger](https://github.com/chatwoot/chatwoot/blob/v4.20.3/lib/webhooks/trigger.rb), [AgentBot webhook job](https://github.com/chatwoot/chatwoot/blob/v4.20.3/app/jobs/agent_bots/webhook_job.rb)
- Provider setup-এ Chatwoot actuation code আছে, যেমন WhatsApp Embedded Signup এবং Instagram sending। Meta Tech Provider access verification, App Review/Advanced Access ও provider assets আলাদা। Embedded Signup version ও channel policy implementation-এর সময় যাচাই করুন। WhatsApp secret configuration, document/size rules, Instagram image/link fallback এবং per-channel messaging windows verify করুন। [Meta Tech Providers](https://developers.facebook.com/docs/development/release/tech-providers/), [WhatsApp Embedded Signup](https://developers.facebook.com/documentation/business-messaging/whatsapp/embedded-signup/overview), [Chatwoot Embedded Signup setup](https://developers.chatwoot.com/self-hosted/configuration/features/integrations/whatsapp-embedded-signup.md)

## অন্য reference architecture

| Candidate | Read-only evidence | বর্তমান plan-এ প্রভাব |
| --- | --- | --- |
| Chatty | `3a7b4abe9dcb95fbef8d660464edfd928c8f0ed6`-এ Next.js/FastAPI/Supabase ও existing catalogue/AI/channel source। `backend/app/routers/multimodal.py`-এর import ও public media paths Plugent-এর CSV preview/private requirement নিজে পূরণ করে না। | Word plan-এর আগের architecture। Selected Chatwoot fork-এ merge করার কাজ নেই। [Chatty source](https://github.com/PersonaliAI/chatty/tree/3a7b4abe9dcb95fbef8d660464edfd928c8f0ed6) |
| FastAPI Full Stack Template | `a79cf1cd4c4b3884b24a9361844726736ae423fb`-এ React/Vite, FastAPI, SQLModel, Alembic, template-local auth, Playwright, OpenAPI client। Current local instructions uv/Python 3.14 ও Bun। | Path 3-এর বিকল্প application foundation। Supabase Auth migration এবং integration bridge ওই পথের আলাদা কাজ। [Template source](https://github.com/fastapi/full-stack-fastapi-template/tree/a79cf1cd4c4b3884b24a9361844726736ae423fb) |

Chatwoot Hub-এর optional network paths ও pinned MIT build-এর operational gates আলাদা নথিতে আছে। [CE independence](07-community-edition-independence.md)
