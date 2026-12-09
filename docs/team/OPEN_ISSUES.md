# Open issues

| Issue | Owner | Next action and evidence |
| --- | --- | --- |
| Independent Gate 1 rerun | A and one independent teammate | Run `f498779` in a clean sandbox, post the exact SHA and result, and let A record Go. [Guide](../../plan/gate-1/README.md) |
| Gemini quota and project plan | A, with C measuring | Orion reports Google AI Studio free tier. Confirm this project's active limits in the console. Prior run returned 81 HTTP 429 responses. [Benchmark](../P2-03_LATENCY_RESULTS.jsonl) |
| Staff notification | C + D, Phase 3 | Connect the stored reason to staff work and an inbox notification, then test acknowledgement, assignment and resume. [Conversation state](../../PlugentBrain/app/services/plugent/assistant/conversation_state.rb), [Phase 3 plan](../../plan/03-meta-inbox-handoff.md) |
| Delivery coverage | B + Orion | Review authoritative DNCC/DSCC and outside examples before real addresses. Unknown areas stay uncertain. [Pilot file](../../PlugentBrain/config/plugent_delivery_zones.json) |
| Thin service evidence, synthetic data only | D + C | Add service-shop and messy messages with fictional data. Obtain team approval before ever testing sanitized real customer messages. [Previous evaluation](../P2-03_FOLLOWUP_REVIEW.md) |
| Credential rotation | A / Orion | Revoke the earlier exposed test credential and put a new key in a private server environment. [Key hygiene](../P2-03_GROUNDED_REPLY_REVIEW.md) |
| Exact stock count exposure | Orion + C | Decide whether each shop should show counts or only availability. [Current template](../../PlugentBrain/app/services/plugent/assistant/reply_templates.rb) |
| Old holdout is used | D | Keep its 36 rows and results unchanged. The fresh 48-case holdout includes 24 service cases and remains unrun. [Reserved fixture](../P2-03_FRESH_HOLDOUT_V2.json). [Old results](../P2-03_HOLDOUT_RESULTS.jsonl) |

The [Test Chat handoff component](../../PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/TestChatHandoff.vue) shows the local waiting state in the verified [browser walkthrough](TEST_CHAT.md). It does not notify a real inbox. Phase 3 needs an authorized conversation-to-staff mapping, a durable notification job with deduplication, an acknowledgement/resume action and a real Meta inbox demo.

[Free-tier quota follow-up](GEMINI_LIMITS.md) records the paced test and console information still needed.


Targeted Bengali complaint, implicit booking and multi-question fixes passed focused specs after the frozen run. Review broader text quality without changing the historical result. [Engineering checkpoint](P2_PHOTO_ACCEPTANCE.md) M058 is approved and passed a standalone safety check. Its original DEV exclusion remains part of the frozen result. [Standalone evidence](M058_SAFETY.md) [Locked evidence](MESSY_V2_LOCKED.md)

| Run 2 open item | Owner | Next action |
| --- | --- | --- |
| Active Gemini limits and rotation | Orion | Confirm RPM, TPM and RPD in AI Studio and verify revocation of the exposed key. [Quota and scan evidence](GEMINI_LIMITS.md) |
| Photo pilot and acceptance | Orion, then tracks C and D | Collect and independently score a fresh photo set against the agreed thresholds. [Acceptance evidence](P2_PHOTO_ACCEPTANCE.md) |
| Buyer-photo backup policy | B and deployment owner | Local staging exercised the upload, cancellation, worker and three backup types. Verify exclusions and retention on the chosen hosting platform, review legacy backups and log archives, and approve the seven-day receipt and restore procedure. [Staging evidence](P2_PHOTO_STAGING_RESTORE.md) · [Operator checklist](P2_PHOTO_LOCAL_RUN.md) |
