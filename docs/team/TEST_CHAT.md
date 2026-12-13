# P2-05a Test Chat

> Owner-only preview. No outbound customer delivery. [Current status and evidence](STATUS.md#start-here)

The Owner dashboard path is `/app/accounts/<accountId>/plugent/test-chat`. Use fictional messages and approved development images when photo preview is enabled. The screen sends a scoped request to Rails, waits for the background job, and shows the reply, waiting reason when applicable, and only the validated shop sources used. New chat starts a new preview without contacting customers. [Vue screen](../../PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/TestChat.vue) · [Controller](../../PlugentBrain/app/controllers/api/v1/accounts/plugent/test_chat_controller.rb) · [Job](../../PlugentBrain/app/jobs/plugent/preview_turn_job.rb)

Text turns expire after 30 minutes and photo turns after five minutes. The queue carries the account, Owner and opaque turn ID, and the preview store removes the submitted text when the job claims it. Rails filters text and the preview token in request logs. A browser account switch or reset discards an earlier reply. Staff and other shops cannot read or send a preview using another Owner's scope. [Preview store](../../PlugentBrain/app/services/plugent/assistant/preview_turns.rb)

The live HTTP smoke passed actual dashboard login, Owner POST 202 and Sidekiq completion, cross-shop turn and token denial, Staff denial, and a 409 for changed input using the same request ID. A direct Rails/Redis probe also passed idempotent replay, source persistence and payment waiting state.

Use the browser script below with the local synthetic fixture file outside Git. Its fixture keys are `owner_a`, `owner_b` and `staff`, each with `account_id`, `email` and `password`. It requires Playwright and local Edge. The script adds fictional catalogue products to the sandbox and restores the changed delivery setting.

```powershell
node PlugentBrain/script/plugent_p205_browser.cjs
```

Set `PLUGENT_PREVIEW_FIXTURES` to the private fixture file and `PLUGENT_PREVIEW_URL` to the loopback app address when it differs. For the UI build, use the existing development image and assets workflow with a sufficient Node heap. This slice uses published settings and template-first replies. Actual staff notification and channel delivery remain Phase 3 work.

## Browser exit test, December 9, 2026

Edge passed at 1440 px and 360 px using the two fictional Owner accounts. The same SKU produced different saved prices, each panel showed only the selected record, and a changed published delivery fee appeared on the next turn. The test restored original settings. Staff could neither open the composer nor submit via API. The other Owner received 404 for the first Owner’s preview. The no-match answer listed no sources, payment showed the waiting item with its reason, and New chat cleared the transcript. The browser recorded zero external requests and no live message, order or booking sends.

The browser used an unminified Vite bundle built offline on the existing local development image and a sandbox-only static-path alias. A fresh minified production bundle was not verified in this checkpoint. The local Docker environment was restored after moving this run’s crash dumps and an unused temporary swap file to D:.

## Check effective preview controls

The checkbox edits the shop-wide assistant flag. An owner can keep it on while Test Chat is disabled by a channel override or by the server. In that case the composer stays disabled. Use **Check again** after the override changes. Settings GET and PATCH return `meta.test_chat` beside the editable `data`. Its `enabled` boolean and nullable `reason` reflect the environment switch, global flag and channel override in that order. Photo matching still has its own availability check.

1. In a fictional shop, submit a text question and wait for completion. Keep the original request in the browser network panel without exporting its token.
2. In another tab, disable the shop assistant. Replay the original POST with the same request ID and poll the turn. Expect HTTP 202 and 200 respectively, both suppressed with no reply, cards, sources, trace or old handoff. No additional job or reservation should appear.
3. Re-enable the shop assistant. A fresh question can run. The previous revision stays suppressed. Disable only the Test Chat channel and reload. The global checkbox stays on. Verify the explanation and disabled composer in both languages.
4. With photo matching configured, hide a previously matched product and retry the completed photo request. Check that both responses omit the hidden match. A second owner cannot read the original turn or reuse its signed session.

The presentation check runs after acceptance. It does not undo committed history or resolve the separate cancellation and memory ordering decision in [checkpoint #15](https://github.com/pointfex-hq/plugent/issues/15).

## Recover a preview without resending

1. Use fictional data. Interrupt the network after submitting a text message or photo, then reconnect. Select **Resume checking** with the keyboard. The browser reads the original turn ID and never uploads the attachment again. A request times out after 15 seconds. Automatic checking pauses after 90 half-second intervals plus network time.
2. While checking or paused, choose **Cancel request**. The current draft clears on confirmation and late results stay out of the transcript. If cancellation cannot be confirmed, check the turn or cancel again. Cancellation does not undo previously accepted history.
3. An expired or missing turn clears the session token. Explicitly submitting again starts a new chat. A failed turn also requires an explicit new submission. The pending ID is held only in this mounted view. Reset, navigation and switching shops discard it and attempt cancellation.
4. Repeat at 360 px. Switch to a second shop and verify no previous draft, reply, handoff, photo or session appears. Staff should see only the owner restriction. Check photo and handoff outcomes on the combined candidate.

## Diagnostic visibility

Only the initiating owner can read a preview trace. The worker stores counts, bounded numeric timing and reservation values, configured model identifiers, recognized provider names and up to 32 events with approved types, tools and statuses. Raw arguments, summaries, provider messages and captions are excluded. Reads apply the same filter to older records. Authorized replies and evidence remain separate. Trace lifetime follows the turn in Redis (30 minutes for text and five for photos). Decide account deletion, log retention and backup expiry before using real customer data.
