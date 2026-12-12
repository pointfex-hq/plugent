# Naim local Phase 2 verification

Verified on December 11, 2026 (Asia/Dhaka), from branch `naim/local-phase2-setup-20261211`.

- Application SHA: `9c065628426a21c3eb51c9ce42faf7255ee1f657`.
- Production image: `sha256:7023fab066f986f8c1bd2706568ff508dc84e4265e282024ecccacaea6e5e103`.
- The image's `/app/.git_sha` matches that application SHA.
- Compose project: `plugent-naim-phase2`; dashboard `http://127.0.0.1:3310`, Mailpit `http://127.0.0.1:3812`.
- Private local state: `/home/naiminator/.local/state/plugent-naim-phase2/`. Credentials are in `ready.json` and `admin.json`; configuration is in `compose.env` and `providers.env`. Keep these files outside Git.
- Local Compose helper: `~/.local/state/plugent-naim-phase2/compose ps` (also accepts `logs`, `stop`, `up -d`). The current agent uses a private Docker socket relay because its process predates the Docker group change. A fresh session with Docker access can use the same Compose arguments with the normal Docker socket.

## Personally reproduced

| Check | Result |
| --- | --- |
| Clean source production build and migration | Passed; revision stamped and checked |
| PostgreSQL, Redis, Mailpit, Rails, Sidekiq, encoder, volatile photo store | Running; health endpoint 200 |
| Restricted role | Rails/Sidekiq configured as `gate1_runtime`; live database connections use it; role has no superuser or RLS bypass |
| Installation onboarding | Completed in headed Chromium using a fictional local administrator |
| Owner/Staff HTTP login | All three return 200 |
| Same SKU in two shops | Correct independent prices, 650 and 820 BDT |
| Cross-shop preview / Staff preview | 404 / 403 |
| Bangla, Banglish, missing product, staff handoff | Completed; subsequent reply suppressed while waiting |
| Caption-free photo pipeline | Synthetic shirt drawing indexed; rotated query returns `NAIM-101` through the worker and browser |
| Desktop and 360 px browser walkthrough | Passed source panel, prices, delivery fee update, missing item, payment waiting state, reset, Staff/foreign denial; no attempted external browser hosts or live message/order sends |
| Groq and Gemini direct endpoint smoke | Both HTTP 200 with the supplied private credentials |
| Actual application provider adapters | Both HTTP 200 and validated structured output; Groq 607 ms, Gemini 3169 ms in this smoke |
| Model-enabled Owner Test Chat | Groq HTTP 200 through Sidekiq, around 780 ms provider time; grounded price preserved |
| Photo UI and responsive resize | Correct card visible at desktop and 360 px after transitions settle |

## Commands and local evidence

Browser tooling is installed outside the checkout. The connected browser host was unavailable; tests used headed local Chromium with Playwright against the real production app and real Sidekiq worker. No API or assistant responses were mocked.

The scripts in the private `browser/` directory are `walkthrough.cjs`, `product.cjs`, `mobile.cjs`, and `show.cjs`. Run them with `PLUGENT_PREVIEW_FIXTURES` pointing to the private `ready.json` and `PLUGENT_PREVIEW_URL=http://127.0.0.1:3310`. The walkthrough is adapted from `PlugentBrain/script/plugent_p205_browser.cjs` for local Chromium and screenshots. It creates fictional catalogue rows; do not run it against real shops. `product.cjs` contains the one-time template selection step and requires a fresh setup profile to replay unchanged.

Screenshots in the same directory include `test-chat-desktop.png`, `test-chat-360.png`, `catalogue-desktop.png`, `business-settings.png`, `handoff.png`, `model-test-chat.png`, `photo-desktop.png`, `photo-360.png`, and `photo-resize-360.png`.

The private provider override passes keys only to Rails and Sidekiq. Fixed-target TCP relays allow TLS connections to Groq and Gemini while the application remains on its internal network. Certificates are verified by the application. The relay target IPs are a local snapshot and must be refreshed if provider DNS changes. Groq is primary, Gemini fallback, using the models already supported by the adapters. Model replies are enabled only for the fictional Shop A Test Chat override.

## Remaining acceptance work

This local walkthrough does not close Phase 1 contract approvals or Phase 2 acceptance. The 152-case ordinary regression, focused Rails/Vue suites, independent 120-positive/120-negative photo evaluation, Bangla-speaking reviewer sign-off, 50-conversation target-host load test, and target backup/deletion rehearsal were not reproduced in this run. The synthetic drawing smoke is pipeline evidence, not independent visual accuracy evidence. Phase 3 live inbox notifications and Phase 4 orders/bookings/receipts remain separate work.

## UI refinement follow-up

The same branch now contains an uncommitted UI refinement across Catalogue, item details, CSV import, Business setup, knowledge intake, Test Chat, photo cards and handoff status. Shared field/file-control utilities retain the existing semantic color tokens. The changes improve page width, spacing, form hierarchy, keyboard focus, touch targets, tabular numbers and response/source readability. Existing copy, authorization and API contracts are retained.

The local stack now runs `plugentbrain:naim-phase2-ui`, image `sha256:47b2d51032ea69cfebc6410ae378ca27095f6820fb6864161db3de92f28807f9`. Its revision marker is `9c065628426a21c3eb51c9ce42faf7255ee1f657-local-ui`, explicitly identifying local changes after the committed baseline. It supersedes the earlier image for this sandbox.

Validation: production build passed; both focused Vue files passed (8 tests). The actual browser walkthrough passed again after deploying the new build. All five main screens were captured at 1440, 768 and 360 px with no horizontal document overflow. The fresh mobile run also checked keyboard focus and reported no uncaught page errors. Current lint still reports 8 errors from the same rules and code present at HEAD (Vue attribute formatting, literal currency text and the existing preview polling loop); it is not a clean lint run. The Impeccable detector returned no findings.

UI screenshots and runners live beside the earlier private evidence with `ui-` filename prefixes. Sleek external connection was declined by the user; refinement proceeded directly against the existing app. No external mobile design was generated.
