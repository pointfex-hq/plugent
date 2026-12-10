# P2-05a Test Chat

The Owner dashboard path is `/app/accounts/<accountId>/plugent/test-chat`. Use fictional text only. The screen sends a scoped request to Rails, waits for the background job, and shows the reply, waiting reason when applicable, and only the validated shop sources used. New chat starts a new preview without contacting customers. [Vue screen](../../PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/TestChat.vue) · [Controller](../../PlugentBrain/app/controllers/api/v1/accounts/plugent/test_chat_controller.rb) · [Job](../../PlugentBrain/app/jobs/plugent/preview_turn_job.rb)

Each turn expires after 30 minutes. The queue carries the account, Owner and opaque turn ID, and the preview store removes the submitted text when the job claims it. Rails filters text and the preview token in request logs. A browser account switch or reset discards an earlier reply. Staff and other shops cannot read or send a preview using another Owner's scope. [Preview store](../../PlugentBrain/app/services/plugent/assistant/preview_turns.rb)

The live HTTP smoke passed actual dashboard login, Owner POST 202 and Sidekiq completion, cross-shop turn and token denial, Staff denial, and a 409 for changed input using the same request ID. A direct Rails/Redis probe also passed idempotent replay, source persistence and payment waiting state.

Use the browser script below with the local synthetic fixture file outside Git. Its fixture keys are `owner_a`, `owner_b` and `staff`, each with `account_id`, `email` and `password`. It requires Playwright and local Edge. The script adds fictional catalogue products to the sandbox and restores the changed delivery setting.

```powershell
node PlugentBrain/script/plugent_p205_browser.cjs
```

Set `PLUGENT_PREVIEW_FIXTURES` to the private fixture file and `PLUGENT_PREVIEW_URL` to the loopback app address when it differs. For the UI build, use the existing development image and assets workflow with a sufficient Node heap. This slice uses published settings and template-first replies. Actual staff notification and channel delivery remain Phase 3 work.

## Browser exit test, December 9, 2026

Edge passed at 1440 px and 360 px using the two fictional Owner accounts. The same SKU produced different saved prices, each panel showed only the selected record, and a changed published delivery fee appeared on the next turn. The test restored original settings. Staff could neither open the composer nor submit via API. The other Owner received 404 for the first Owner’s preview. The no-match answer listed no sources, payment showed the waiting item with its reason, and New chat cleared the transcript. The browser recorded zero external requests and no live message, order or booking sends.

The browser used an unminified Vite bundle built offline on the existing local development image and a sandbox-only static-path alias. A fresh minified production bundle was not verified in this checkpoint. The local Docker environment was restored after moving this run’s crash dumps and an unused temporary swap file to D:.
