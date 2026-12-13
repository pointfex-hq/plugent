# Change history

## 14 December 2026 · Phase 2 handoff

[PR #58](https://github.com/pointfex-hq/plugent/pull/58) merged photo filtering, Banglish budget handling and local benchmark improvements. #18 closed. See [current status](STATUS.md), [evidence](PHASE_2_QUALITY_CHECKS.md) and [remaining proposals](../../plan/phase-2-remaining.md).

Baseline `f498779` is the pinned Gate 1 candidate. [Gate evidence](../../plan/gate-1/GO-NO-GO.md). Older test results refer to combined checkpoints where a commit has no separate test record.

## bbf4270 · 2026-12-07 · Gate 1 / workflow

pramit. Assign Gate 1, phase cleanup, and team review handoffs.

Files: [README.md](../../README.md), [plan/01-foundation.md](../../plan/01-foundation.md), [plan/02-ai-product-discovery.md](../../plan/02-ai-product-discovery.md) and 4 more; see `git show --stat bbf4270`.

Workflow documentation; independent run not recorded. [Evidence](../../plan/team-workflow.md)

## b5adc84 · 2026-12-08 · C08 / deployment

pramit. Document deployment dependencies and channel onboarding by phase.

Files: [plan/Plugent Deployment and MVP Acceptance Guide.md](../../plan/Plugent%20Deployment%20and%20MVP%20Acceptance%20Guide.md).

Dependency documentation; no live channel test recorded. [Evidence](../../plan/team-workflow.md)

## 53a03ea · 2026-12-09 · C01–C04

pramit. fix(plugent): make local builds reproducible and contain hosted services.

Files: [PlugentBrain/app/javascript/dashboard/components-next/sidebar/SidebarProfileMenu.vue](../../PlugentBrain/app/javascript/dashboard/components-next/sidebar/SidebarProfileMenu.vue), [PlugentBrain/app/javascript/dashboard/components-next/year-in-review/slides/ThankYouSlide.vue](../../PlugentBrain/app/javascript/dashboard/components-next/year-in-review/slides/ThankYouSlide.vue), [PlugentBrain/app/javascript/dashboard/constants/billing.js](../../PlugentBrain/app/javascript/dashboard/constants/billing.js) and 24 more; see `git show --stat 53a03ea`.

Source build and scoped browser/worker passed. [Evidence](../../plan/evidence/phase1-progress.md)

## 298bfec · 2026-12-09 · P1-06

pramit. feat(plugent): isolate catalogue data with PostgreSQL policies.

Files: [PlugentBrain/app/controllers/super_admin/accounts_controller.rb](../../PlugentBrain/app/controllers/super_admin/accounts_controller.rb), [PlugentBrain/app/jobs/delete_object_job.rb](../../PlugentBrain/app/jobs/delete_object_job.rb), [PlugentBrain/app/models/plugent/catalogue_item.rb](../../PlugentBrain/app/models/plugent/catalogue_item.rb) and 8 more; see `git show --stat 298bfec`.

Runtime-role and cross-shop probes passed. [Evidence](../../plan/evidence/phase1-progress.md)

## ffc40f3 · 2026-12-09 · P1-07

pramit. feat(plugent): add authenticated catalogue create and list.

Files: [PlugentBrain/app/controllers/api/v1/accounts/plugent/catalogue_controller.rb](../../PlugentBrain/app/controllers/api/v1/accounts/plugent/catalogue_controller.rb), [PlugentBrain/app/models/plugent/catalogue_item.rb](../../PlugentBrain/app/models/plugent/catalogue_item.rb), [PlugentBrain/config/locales/bn.yml](../../PlugentBrain/config/locales/bn.yml) and 2 more; see `git show --stat ffc40f3`.

Owner/Staff catalogue API checks passed. [Evidence](../../plan/evidence/phase1-progress.md)

## ab104dc · 2026-12-09 · P1-08

pramit. feat(plugent): add bilingual catalogue dashboard.

Files: [PlugentBrain/app/javascript/dashboard/components-next/sidebar/Sidebar.vue](../../PlugentBrain/app/javascript/dashboard/components-next/sidebar/Sidebar.vue), [PlugentBrain/app/javascript/dashboard/i18n/locale/en/plugentCatalogue.json](../../PlugentBrain/app/javascript/dashboard/i18n/locale/en/plugentCatalogue.json), [PlugentBrain/app/javascript/dashboard/routes/dashboard/dashboard.routes.js](../../PlugentBrain/app/javascript/dashboard/routes/dashboard/dashboard.routes.js) and 4 more; see `git show --stat ab104dc`.

Catalogue browser save and reload passed. [Evidence](../../plan/evidence/phase1-progress.md)

## ff76a76 · 2026-12-09 · P1-09

pramit. test(plugent): cover catalogue save and shop switching.

Files: [PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/Catalogue.spec.js](../../PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/Catalogue.spec.js).

Two focused Vue cases passed. [Evidence](../../plan/evidence/phase1-progress.md)

## d133fdf · 2026-12-09 · P1-06/07

pramit. refactor(plugent): simplify catalogue validation and policy setup.

Files: [PlugentBrain/app/controllers/api/v1/accounts/plugent/catalogue_controller.rb](../../PlugentBrain/app/controllers/api/v1/accounts/plugent/catalogue_controller.rb), [PlugentBrain/app/services/plugent/shop_context.rb](../../PlugentBrain/app/services/plugent/shop_context.rb), [PlugentBrain/db/plugent/catalogue_schema_v1.rb](../../PlugentBrain/db/plugent/catalogue_schema_v1.rb).

Combined catalogue and database policy probes passed. [Evidence](../../plan/evidence/phase1-progress.md)

## 9f1d74b · 2026-12-09 · P1-09

pramit; approved by Orion. docs(plugent): record local catalogue demo evidence.

Files: [plan/evidence/phase1-progress.md](../../plan/evidence/phase1-progress.md).

First browser demo evidence recorded. [Evidence](../../plan/evidence/phase1-progress.md)

## 1e7ff01 · 2026-12-09 · P1-12

pramit. feat(plugent): add saved business setup and owner knowledge.

Files: [PlugentBrain/app/controllers/api/v1/accounts/plugent/base_controller.rb](../../PlugentBrain/app/controllers/api/v1/accounts/plugent/base_controller.rb), [PlugentBrain/app/controllers/api/v1/accounts/plugent/knowledge_controller.rb](../../PlugentBrain/app/controllers/api/v1/accounts/plugent/knowledge_controller.rb), [PlugentBrain/app/controllers/api/v1/accounts/plugent/settings_controller.rb](../../PlugentBrain/app/controllers/api/v1/accounts/plugent/settings_controller.rb) and 23 more; see `git show --stat 1e7ff01`.

Saved setup and knowledge browser/API checks passed. [Evidence](../../plan/evidence/phase1-progress.md)

## a0595ee · 2026-12-09 · P1-13

pramit. feat(plugent): preview and confirm Bangla catalogue imports.

Files: [PlugentBrain/app/controllers/api/v1/accounts/plugent/base_controller.rb](../../PlugentBrain/app/controllers/api/v1/accounts/plugent/base_controller.rb), [PlugentBrain/app/controllers/api/v1/accounts/plugent/catalogue_controller.rb](../../PlugentBrain/app/controllers/api/v1/accounts/plugent/catalogue_controller.rb), [PlugentBrain/app/controllers/api/v1/accounts/plugent/catalogue_imports_controller.rb](../../PlugentBrain/app/controllers/api/v1/accounts/plugent/catalogue_imports_controller.rb) and 22 more; see `git show --stat a0595ee`.

Bangla import, replay and competing writes passed. [Evidence](../../plan/evidence/phase1-progress.md)

## a939cff · 2026-12-09 · P1-12/13

pramit. fix(plugent): load catalogue and setup errors in English.

Files: [PlugentBrain/config/locales/en.yml](../../PlugentBrain/config/locales/en.yml).

English error path correction recorded with demo revision. [Evidence](../../plan/evidence/phase1-progress.md)

## b058bb7 · 2026-12-09 · P1-12/13

pramit. test(plugent): record setup and import acceptance evidence.

Files: [PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/Catalogue.spec.js](../../PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/Catalogue.spec.js), [plan/evidence/phase1-progress.md](../../plan/evidence/phase1-progress.md).

Setup and import acceptance evidence recorded. [Evidence](../../plan/evidence/phase1-progress.md)

## 8c7012b · 2026-12-09 · P1-10–15

pramit. Complete Phase 1 catalogue, templates, and import lifecycle.

Files: [PlugentBrain/app/controllers/api/v1/accounts/plugent/base_controller.rb](../../PlugentBrain/app/controllers/api/v1/accounts/plugent/base_controller.rb), [PlugentBrain/app/controllers/api/v1/accounts/plugent/catalogue_controller.rb](../../PlugentBrain/app/controllers/api/v1/accounts/plugent/catalogue_controller.rb), [PlugentBrain/app/controllers/api/v1/accounts/plugent/catalogue_images_controller.rb](../../PlugentBrain/app/controllers/api/v1/accounts/plugent/catalogue_images_controller.rb) and 31 more; see `git show --stat 8c7012b`.

Full catalogue flow, six templates and private media checked. [Evidence](../../plan/evidence/phase1-progress.md)

## 6555a8c · 2026-12-09 · P1-10

pramit. Translate private catalogue details into Bangla.

Files: [PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/bn.json](../../PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/bn.json).

Bangla catalogue details exercised in local full flow. [Evidence](../../plan/evidence/phase1-progress.md)

## 55e6296 · 2026-12-09 · P1-14/15

pramit. Record Phase 1 full-flow, Excel, and recovery evidence.

Files: [plan/01-foundation.md](../../plan/01-foundation.md), [plan/10-phase-1-system-design.md](../../plan/10-phase-1-system-design.md), [plan/evidence/phase1-progress.md](../../plan/evidence/phase1-progress.md).

Excel, recovery and isolated restart evidence recorded. [Evidence](../../plan/evidence/phase1-progress.md)

## a4d4c53 · 2026-12-09 · P1 regression

pramit. test(plugent): fix frontend setup and branding expectations.

Files: [PlugentBrain/app/javascript/dashboard/routes/dashboard/settings/billing/specs/LegalComplianceCard.spec.js](../../PlugentBrain/app/javascript/dashboard/routes/dashboard/settings/billing/specs/LegalComplianceCard.spec.js), [PlugentBrain/package.json](../../PlugentBrain/package.json), [PlugentBrain/pnpm-lock.yaml](../../PlugentBrain/pnpm-lock.yaml) and 3 more; see `git show --stat a4d4c53`.

Full frontend suite passed in combined run. [Evidence](../../plan/evidence/phase1-progress.md)

## a4e17f1 · 2026-12-09 · P1 regression

pramit. test(plugent): cover local onboarding, mail, and scheduled jobs.

Files: [PlugentBrain/config/schedule.yml](../../PlugentBrain/config/schedule.yml), [PlugentBrain/spec/configs/schedule_spec.rb](../../PlugentBrain/spec/configs/schedule_spec.rb), [PlugentBrain/spec/controllers/installation/onboarding_controller_spec.rb](../../PlugentBrain/spec/controllers/installation/onboarding_controller_spec.rb) and 2 more; see `git show --stat a4e17f1`.

Onboarding, mail and job changes included in passing Rails suite. [Evidence](../../plan/evidence/phase1-progress.md)

## b236f15 · 2026-12-09 · P1 regression

pramit. test(plugent): isolate metadata and configuration fixtures.

Files: [PlugentBrain/spec/lib/config_loader_spec.rb](../../PlugentBrain/spec/lib/config_loader_spec.rb), [PlugentBrain/spec/services/website_branding_service_spec.rb](../../PlugentBrain/spec/services/website_branding_service_spec.rb).

Isolation fixture changes included in passing Rails suite. [Evidence](../../plan/evidence/phase1-progress.md)

## 0b22ace · 2026-12-09 · P1-02

pramit. fix(docker): build development services from the local Plugent image.

Files: [PlugentBrain/.gitattributes](../../PlugentBrain/.gitattributes), [PlugentBrain/docker-compose.yaml](../../PlugentBrain/docker-compose.yaml), [PlugentBrain/docker/dockerfiles/rails.Dockerfile](../../PlugentBrain/docker/dockerfiles/rails.Dockerfile) and 3 more; see `git show --stat 0b22ace`.

Development images built and booted locally. [Evidence](../../plan/evidence/phase1-progress.md)

## 81e4de8 · 2026-12-09 · P1-02/15

pramit. fix(docker): connect development Vite and record Phase 1 verification.

Files: [PlugentBrain/docker-compose.yaml](../../PlugentBrain/docker-compose.yaml), [plan/evidence/phase1-progress.md](../../plan/evidence/phase1-progress.md).

Rails, Vite and Sidekiq smoke passed. [Evidence](../../plan/evidence/phase1-progress.md)

## 4a80fd4 · 2026-12-09 · P2 architecture

pramit. docs(plugent): add AI engine architecture blueprint.

Files: [docs/AI_ENGINE_ARCHITECTURE_PLAN.md](../../docs/AI_ENGINE_ARCHITECTURE_PLAN.md).

Architecture review, documentation only. [Evidence](../AI_ENGINE_ARCHITECTURE_PLAN.md)

## 88bc0f1 · 2026-12-09 · P2 architecture

pramit. docs(plugent): narrow the Phase 2 blueprint and update cost estimates.

Files: [docs/AI_ENGINE_ARCHITECTURE_PLAN.md](../../docs/AI_ENGINE_ARCHITECTURE_PLAN.md).

Pricing/scope review, documentation only. [Evidence](../AI_ENGINE_ARCHITECTURE_PLAN.md)

## de05404 · 2026-12-09 · P2-01

pramit; approved by Orion. feat(plugent): define P2-01 contract and delivery zones.

Files: [PlugentBrain/app/controllers/api/v1/accounts/plugent/settings_controller.rb](../../PlugentBrain/app/controllers/api/v1/accounts/plugent/settings_controller.rb), [PlugentBrain/app/javascript/dashboard/i18n/locale/en/plugentSetup.json](../../PlugentBrain/app/javascript/dashboard/i18n/locale/en/plugentSetup.json), [PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/Setup.vue](../../PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/Setup.vue) and 11 more; see `git show --stat de05404`.

Migration and desktop/360 px Owner settings passed. [Evidence](../P2-01_TEST_CHAT_CONTRACT.md)

## b3b2f30 · 2026-12-09 · P2-02

pramit; approved by Orion. feat(plugent): add P2-02 shop-scoped assistant retrieval.

Files: [PlugentBrain/app/services/plugent/assistant/retrieval.rb](../../PlugentBrain/app/services/plugent/assistant/retrieval.rb).

Restricted-role two-shop retrieval probe passed. [Evidence](../P2-01_TEST_CHAT_CONTRACT.md)

## d329b2d · 2026-12-09 · P2-03

pramit; approved by Orion. feat(plugent): ground P2-03 replies in verified shop data.

Files: [PlugentBrain/app/services/plugent/assistant/gemini.rb](../../PlugentBrain/app/services/plugent/assistant/gemini.rb), [PlugentBrain/app/services/plugent/assistant/grounded_reply.rb](../../PlugentBrain/app/services/plugent/assistant/grounded_reply.rb), [PlugentBrain/app/services/plugent/assistant/reply_budget.rb](../../PlugentBrain/app/services/plugent/assistant/reply_budget.rb) and 6 more; see `git show --stat d329b2d`.

Focused Rails/Redis/PostgreSQL probe passed; live provider had timeouts. [Evidence](../P2-03_FOLLOWUP_REVIEW.md)

## bdfb401 · 2026-12-09 · P2-03

pramit. feat(plugent): refine P2-03 replies and add grounded catalogue discovery.

Files: [PlugentBrain/app/services/plugent/assistant/conversation_state.rb](../../PlugentBrain/app/services/plugent/assistant/conversation_state.rb), [PlugentBrain/app/services/plugent/assistant/grounded_reply.rb](../../PlugentBrain/app/services/plugent/assistant/grounded_reply.rb), [PlugentBrain/app/services/plugent/assistant/reply_templates.rb](../../PlugentBrain/app/services/plugent/assistant/reply_templates.rb) and 12 more; see `git show --stat bdfb401`.

152/152 review, 100/100 paraphrases, 28/36 holdout. [Evidence](../P2-03_FOLLOWUP_REVIEW.md)

## 420de9b · 2026-12-09 · Team onboarding

pramit. Added the eight team handoff documents and linked them from Phase 1 evidence. Documentation-only change. [Start here](STATUS.md)

## fe123ed · 2026-12-09 · P2-03 wording

pramit. Updated reply templates, catalogue comparisons and budget handling. The 152-case review and focused repeated-zone handoff probe passed. [Samples](WORDING_SAMPLES.md)

## d9110ce · 2026-12-09 · P2-03 phone and abuse

pramit. Added format validation and calm abuse replies. Twelve fresh cases passed. The 48-case new holdout is reserved. [New cases](../P2-03_REVIEW_ADDITIONS.jsonl) · [New holdout](../P2-03_FRESH_HOLDOUT_V2.json)

## f541afa · 2026-12-09 · P2-05a handoff presentation

pramit. Added a waiting-for-human component. Localized payment label, empty state and safe unknown-reason fallback passed a Node check. [Component](../../PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/TestChatHandoff.vue)

## 8f719bf · 2026-12-09 · P2-03 quotas

pramit. Paced six Gemini attempts. Four completed and two timed out, with zero 429s. [Evidence](GEMINI_LIMITS.md)

## f764257 · 2026-12-09 · P2-03 generalization

pramit. Checked 30 separately written messages. Twenty-five passed and five gaps were preserved for review. [Evidence](MESSY_REVIEW.md)

## Phase 2 Run 2 · 2026-12-09 · P2-05a verification and P2-04 design

Built the minified image from `74657f3`, passed the desktop and 360 px Edge walkthrough, verified M058 separately, checked current configured credentials and prepared the photo design for Orion. [Run 2 evidence](P2_RUN2_VERIFICATION.md) · [Photo plan](P2-04_PHOTO_PLAN.md)

## Phase 2 · 2026-12-10 · Part 0 audit

Recorded the local T1 sign-off, audited the pending implementation at `bcef23a`, and archived the sanitized fictional Gemini and Groq results. Intake splitting and Eid offer relevance remain open. This checkpoint contains documentation and evaluation evidence. [Audit and runners](../../plan/evidence/phase2-answer-quality/README.md)

## Phase 2 · 2026-12-10 · Parts 2–4

Added deterministic intake splitting and privacy screening, the dated-offer lookup and current-price fallback, shop-scoped aliases, and tighter reply validation. Verified the Owner browser workflow at 1440 px and 360 px. The final ordinary gate passed 152/152 with zero provider calls. The fresh local and Groq paths each scored 34 full, 17 partial and four failed conversations. The candidate stays off by default. [Results and follow-up gaps](../../plan/evidence/phase2-answer-quality/fresh-evaluation.md)


## 92187e0 · 2026-12-10 · Phase 2 freeze

Recognizes attached Bangla particles, reuses corrected sizes and courier areas, reads scoped service prices and searches policy bodies. Adds an Owner photo switch and global Test Chat kill switch. Photo cards recheck matched size, colour, variant stock and reference eligibility before display. [Local verification](../../plan/evidence/phase2-answer-quality/fresh-evaluation.md#phase-2-freeze)


## Phase 2 reply and Docker follow-up

`0a289be` recognizes Bangla booking requests and English staff requests, and quotes published service prices by name. Production Docker builds use the locked musl packages and omit source maps by default. The six new reply regressions and the production image export passed. [Verification and commands](../../plan/evidence/phase2-answer-quality/fresh-evaluation.md#phase-2-reply-follow-up)
