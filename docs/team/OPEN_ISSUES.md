# Open issues

**16 December 2026 · Implementation merged, acceptance pending.** [#99](https://github.com/pointfex-hq/plugent/issues/99) has six completed packages. PRs [#109](https://github.com/pointfex-hq/plugent/pull/109)–[#114](https://github.com/pointfex-hq/plugent/pull/114) integrated them into `dev` at [`3bde6a5`](https://github.com/pointfex-hq/plugent/commit/3bde6a5420749005a9c1088c1932fc0ddd94257c).

| Package | Issue | Status |
| --- | --- | --- |
| 2.7-01 | [#100](https://github.com/pointfex-hq/plugent/issues/100) Production readiness audit and owner decisions | Merged in [#109](https://github.com/pointfex-hq/plugent/pull/109) |
| 2.7-02 | [#101](https://github.com/pointfex-hq/plugent/issues/101) Conversation accuracy and commercial safeguards | Merged in [#110](https://github.com/pointfex-hq/plugent/pull/110) |
| 2.7-03 | [#102](https://github.com/pointfex-hq/plugent/issues/102) Memory, concurrency and spend protection | Merged in [#111](https://github.com/pointfex-hq/plugent/pull/111) |
| 2.7-04 | [#103](https://github.com/pointfex-hq/plugent/issues/103) Knowledge gaps and complaint handling | Merged in [#112](https://github.com/pointfex-hq/plugent/pull/112) |
| 2.7-05 | [#104](https://github.com/pointfex-hq/plugent/issues/104) Preflight tooling and scripted regression suite | Merged in [#113](https://github.com/pointfex-hq/plugent/pull/113) |
| 2.7-06 | [#105](https://github.com/pointfex-hq/plugent/issues/105) Live provider calibration and reliability | Open |
| 2.7-07 | [#106](https://github.com/pointfex-hq/plugent/issues/106) Local load, recovery and rollback rehearsal | Merged in [#114](https://github.com/pointfex-hq/plugent/pull/114) |
| 2.7-08 | [#107](https://github.com/pointfex-hq/plugent/issues/107) Independent evaluation and acceptance | Open |
| 2.7-09 | [#108](https://github.com/pointfex-hq/plugent/issues/108) Final evidence and owner sign-off | Open |

Keep the underlying acceptance issues open until their criteria are met.

The [v4 plan](../../plan/phase-2-improvements/README.md) defines Phase 2.5–2.7 scope, and the [Phase 2.7 readiness report](../../plan/phase-2-improvements/2.7-production-readiness-report.md) + [Stage A decisions](../../plan/phase-2-improvements/2.7-owner-decisions.md) record current direction. See the [Q6 Historical Resolution Register](../../plan/phase-2-improvements/2.7-stage-b-historical-resolution.md) for all open and historical obligations.

[Current project status](STATUS.md) · [Proposed remaining work](../../plan/phase-2-remaining.md) · [Live GitHub issues](https://github.com/pointfex-hq/plugent/issues)

## Next tickets in dependency order

Confirm current issue state on GitHub before starting. Phase 2.5 ([#61](https://github.com/pointfex-hq/plugent/issues/61), `#62`–`#68`, PRs `#81`–`#88`) and Phase 2.6 ([#69](https://github.com/pointfex-hq/plugent/issues/69), `#70`–`#79`, PRs `#89`–`#98`) are **merged into `dev` (`7360278`) and CLOSED**.

| Issue | Status on GitHub | Outstanding evidence or decision |
| --- | --- | --- |
| [#15](https://github.com/pointfex-hq/plugent/issues/15) | OPEN | Technical owner and Member C approvals recorded. Amend protocol for Torve AI (`laguna-xs-2-1`) if used in Stage G (`Q4`) and confirm a named fluent Bangla reviewer before Step 22 |
| [#11](https://github.com/pointfex-hq/plugent/issues/11) | OPEN | Execute and review the 12 fresh Phase 2.1 cases (`P2_1_AGENT_FRESH_EVAL.json` or unseen reviewer replacement) under the agreed protocol |
| [#19](https://github.com/pointfex-hq/plugent/issues/19) | OPEN | Review the separate 12 Phase 2.2 conversations (`P2_2_AGENT_FRESH_EVAL.json` or unseen reviewer replacement), report language buckets and critical errors (0/12 reviewed) |
| [#49](https://github.com/pointfex-hq/plugent/issues/49) | OPEN | [Local load and rollback passed](../../plan/phase-2-improvements/2.7-offline-handoff.md). Verify the full dashboard, shop switching, integrated freeze and seven-day retention across recoverable copies |
| [#50](https://github.com/pointfex-hq/plugent/issues/50) | OPEN | Reconcile all evidence, [Q6 historical resolution register](../../plan/phase-2-improvements/2.7-stage-b-historical-resolution.md), PR `#3` (`7f18c529` ancestor of `7360278`), and explicit text-only scope exclusion (`Q3`). Owner records the final decision last |
| [#32](https://github.com/pointfex-hq/plugent/issues/32) | OPEN | Repository workflow requirement implemented in PR `#31` (`4103675`, ancestor `ce60173` in `7360278`); verify compliance on every PR and keep open until owner closes |

Open unmerged PR: [PR #1](https://github.com/pointfex-hq/plugent/pull/1) (`dev` → `main`) — remains blocked until Phase 2.7 acceptance and explicit owner authorization. Do not close GitHub issues or reopen completed Phase 2.5/2.6 implementation work solely because separate acceptance checks remain.

## Phase 2 freeze

Booking, service-price and staff-request follow-up passed six newly worded regressions and a separate restricted-database probe. The reserved 42/48 score remains historical. [New evidence](../../plan/evidence/phase2-answer-quality/fresh-evaluation.md#phase-2-reply-follow-up)

| Open check | Evidence needed |
| --- | --- |
| Independent language review | Review the 25 generated Bangla/Banglish samples and add new two-turn conversations. Record correctness, naturalness, clarification and handoff. |
| Independent photo acceptance | Score 120 positives and 120 negatives at the frozen revision. At least 102 top-three hits, at most six false acceptances, and zero foreign, hidden, removed or ineligible results. |
| Target host | Collect latency, memory and queue measurements for 100 turns across 50 concurrent conversations. Repeat deletion and backup restore on the deployed stack. |
| Optional provider pilot | Verify active account limits, billing, privacy and retention settings. Keep model replies off pending approval and evidence of a quality gain. |

[Teammate commands](HOW_TO_RUN.md#phase-2-teammate-checks) · [Scored evidence](../../plan/evidence/phase2-answer-quality/fresh-evaluation.md#phase-2-freeze)

## Historical backlog and release considerations

The following track assignments, T-series rows and earlier run notes are retained for context. Verify any unresolved release risk before rollout. Use the GitHub queue above for scheduling.

### Phase 2 answer-quality tickets

The table below records the earlier deterministic answer-quality plan. Its single-call and dependency guidance belongs to that baseline. The current Phase 2.2 issue sequence is linked above.

| Ticket and dependency | Owner and reviewer | Observable exit test |
| --- | --- | --- |
| T1 · Phase 2 Interpreter seam · Verified locally, Track D sign-off | Track C, reviewed by Track D | Track D verified the six-file uncommitted working tree at HEAD `bcef23a2c17e740d98724204c156302948eb48eb`. The ordinary suite, focused Rails specs and probes passed, including the confirmed-area and confirmed-variant follow-ups. [Recorded evidence](STATUS.md#phase-2-t1-sign-off) |
| T9 · Publication and source rules. Requires T1. | Track B, Track C reviews | Fixture tests exclude draft, private, expired and foreign-shop entries before answer context is built. Verify shop, category and product applicability, product exceptions, and source revisions. |
| T10 · Owner intake and PostgreSQL knowledge retrieval. Requires T9. | Track B owns knowledge and tenant scope. Track C implements Rails retrieval. Track D reviews the Owner workflow. | Paste or dictate, review and manually publish with the model off. Find an approved entry through its body in the right scope, hide it after expiry, and show its revision in Test Chat. The same exact SKU still resolves in the authorized shop. |
| T7 · Bounded model-written replies and clarification. Requires T10, T2 and T3. | Track C, Tracks B and D review grounding, tenant scope and conversation quality | Rails allows at most one model call per turn, retains control of facts and commitments, and falls back locally on invalid output, quota, or timeout. Verify the default-off setting, at most one useful question, correction handling, and safety, payment, refund action, human request and takeover priority. |
| T4 · Owner Test Chat comparison and pilot decision. Requires T7. | Track D leads the comparison, Track B reviews source and tenant checks, and Track A reviews provider readiness and approves rollout. | Score 30–50 fresh fictional multilingual conversations against the local path. Repeat difficult cases, record the Bangla-speaking review and miss categories, and rerun the ordinary and focused regression gates. Verify that a shadow comparison leaves conversation state unchanged and emits only the normal preview reply. Demonstrate reverting to the local path in preview. Track A reviews quota, cost, and rollback evidence before approving any pilot. |

### Settings, adapter, and photo tickets

These are earlier acceptance and deferred items. Use the current ownership and scope before scheduling any of them for Phase 2.2–2.4.

| Ticket and dependency | Owner and outcome | Exit test |
| --- | --- | --- |
| T2 · Versioned feature settings. Requires T1. | B + C, D reviews. Owner-visible shop defaults and channel overrides for assistant, photos, optional interpretation and model-written replies. | Both shops can set independent policies. Model-written replies start disabled. Staff and foreign writes fail. Queue a reply, disable the feature or take over before send, and verify the result is suppressed. |
| T3 · Adapter contract tests. Requires T1. | C, B reviews. Exercise the interpreter and encoder contracts against local adapters and a simulated alternate. | Invalid actions and wrong vector versions or dimensions are refused. Deadline, quota and malformed-result tests fall back locally. New index generations never read old vectors. |
| T5 · Rank distinct photo products. Requires the current photo baseline and frozen development comparison. | B + C, D reviews. Merge multiple references for one product into a single candidate. | A fixture with several close photos of one SKU still shows other eligible near candidates. Verify wrong-shop, hidden, removed, colour-conflict, no-match and latency regressions. |
| T6 · Stock and variant eligibility. Requires T5 for photo cards and a Phase 4 quote interface for purchases. | B + C, D reviews. Check the selected variant immediately before the card is sent and again before a purchase is committed. | Unknown stock can be shown as unknown without a purchase action. Sold-out or wrong-colour variants cannot be bought. Concurrent confirmation of a last unit creates at most one order. |
| T8 · Burst grouping. Requires T2, T7 and Phase 3 channel deduplication. | C + D, B reviews. Combine related attachments in one turn without slowing ordinary text. | Replay three rapid images, overlapping captions and duplicate events across shops. Each logical turn sends one reply. A takeover during grouping suppresses it. Record queue and response latency. |

## Release evidence still open

Earlier review notes follow. See the current queue above for progress since these reviews.

The original isolated evaluation found merged public drafts, a mismatched Eid FAQ and repeated framing. The later fixes and fresh results are recorded below. Gemini's active plan and limits still require console evidence. [Recorded failures and samples](../../plan/evidence/phase2-answer-quality/README.md)

### Current answer-quality review

Separate intake drafts and the desktop and mobile Owner review passed locally. The focused offer and alias checks passed. Fresh testing still found gaps in attached Bangla SKU suffixes, variant corrections, delivery rephrasings, service handoff and policy-body matching. Groq matched the local verdict counts and Gemini remained unavailable. Bangla-speaking review and the decision on any continued candidate work remain open. [Misses and fallbacks](../../plan/evidence/phase2-answer-quality/fresh-misses.md) · [Evaluation and limits](../../plan/evidence/phase2-answer-quality/fresh-evaluation.md)

### Part 1 provider review

The shared Gemini and Groq adapter and bounded fallback are implemented for review. Active account tiers and the paid limits for a model-assisted pilot remain unverified. The isolated Groq smoke returned 1,000 daily requests and 8,000 tokens per minute in its headers. That token budget supports 11 model replies per minute at the measured 721-token size. Gemini returned HTTP 503. [Provider limits, contract and smoke](../../plan/evidence/phase2-answer-quality/provider-layer.md)

Before any customer-data use, verify billing and data controls in the deployment's provider console. On December 10, 2026, the unpaid Gemini terms permitted product improvement and human review. Paid Gemini excludes product improvement, but abuse monitoring can retain prompts and responses for 55 days and allow authorized review. Groq's standard inference policy excludes training for Groq's own purposes and allows up to 30 days of reliability or abuse retention, with Zero Data Retention available to all customers. The active ZDR setting and tier-specific human access terms remain unverified. Keep customer data out of free tiers. [Gemini terms](https://ai.google.dev/gemini-api/terms) · [Gemini abuse monitoring](https://ai.google.dev/gemini-api/docs/usage-policies) · [Groq data controls](https://console.groq.com/docs/your-data) · [Groq Trust Center](https://trust.groq.com/faq)

| Issue | Owner | Next action and evidence |
| --- | --- | --- |
| Phase 1 contract and integration | A with B, C and D | Gate 1 Go is recorded at `cbdff1f`. Record Phase 1 contract approvals and the accepted integration revision separately. [Decision](../../plan/gate-1/GO-NO-GO.md) |
| Gemini quota and project plan | A, with C measuring | Orion reports Google AI Studio free tier. Confirm this project's active limits in the console. Prior run returned 81 HTTP 429 responses. [Benchmark](../P2-03_LATENCY_RESULTS.jsonl) |
| Staff notification | C + D, Phase 3 | Connect the stored reason to staff work and an inbox notification, then test acknowledgement, assignment and resume. [Conversation state](../../PlugentBrain/app/services/plugent/assistant/conversation_state.rb), [Phase 3 plan](../../plan/03-meta-inbox-handoff.md) |
| Delivery coverage | B + Orion | Review authoritative DNCC/DSCC and outside examples before real addresses. Unknown areas stay uncertain. [Pilot file](../../PlugentBrain/config/plugent_delivery_zones.json) |
| Thin service evidence, synthetic data only | D + C | Add service-shop and messy messages with fictional data. Obtain team approval before ever testing sanitized real customer messages. [Previous evaluation](../P2-03_FOLLOWUP_REVIEW.md) |
| Credential rotation | A / Orion | Verify revocation of the earlier exposed test credential and keep its replacement in the private runtime environment. [Key hygiene](../P2-03_GROUNDED_REPLY_REVIEW.md) |
| Inherited contact fixtures | A + B | Confirm the provenance of contact and address samples in imported mail and CRM test fixtures before sharing the branch with a wider audience. The docs review did not establish whether every sample is fictional or public. |
| Customer-facing availability | Member A | Apply the approved availability default and preserve unknown stock. [Phase 2.2 product rules](PHASE_2_2_AGENTIC_CONVERSATIONS.md#owner-approved-product-rules) |
| Old holdout is used | D | Keep its 36 rows and results unchanged. The fresh 48-case holdout was run once after freeze and scored 42/48. [Reserved fixture](../P2-03_FRESH_HOLDOUT_V2.json). [Old results](../P2-03_HOLDOUT_RESULTS.jsonl) |

The [Test Chat handoff component](../../PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/TestChatHandoff.vue) shows the local waiting state in the verified [browser walkthrough](TEST_CHAT.md). It does not notify a real inbox. Phase 3 needs an authorized conversation-to-staff mapping, a durable notification job with deduplication, an acknowledgement/resume action and a real Meta inbox demo.

[Free-tier quota follow-up](GEMINI_LIMITS.md) records the paced test and console information still needed.


Targeted Bengali complaint, implicit booking and multi-question fixes passed focused specs after the frozen run. Review broader text quality without changing the historical result. [Engineering checkpoint](P2_PHOTO_ACCEPTANCE.md) M058 is approved and passed a standalone safety check. Its original DEV exclusion remains part of the frozen result. [Standalone evidence](M058_SAFETY.md) [Locked evidence](MESSY_V2_LOCKED.md)

| Run 2 open item | Owner | Next action |
| --- | --- | --- |
| Active Gemini limits and rotation | Orion | Confirm RPM, TPM and RPD in AI Studio and verify revocation of the exposed key. [Quota and scan evidence](GEMINI_LIMITS.md) |
| Photo pilot and acceptance | Orion, then tracks C and D | Collect and independently score a fresh photo set against the agreed thresholds. [Acceptance evidence](P2_PHOTO_ACCEPTANCE.md) |
| Buyer-photo backup policy | B and deployment owner | Local staging exercised the upload, cancellation, worker and three backup types. Verify exclusions and retention on the chosen hosting platform, review legacy backups and log archives, and approve the seven-day receipt and restore procedure. [Staging evidence](P2_PHOTO_STAGING_RESTORE.md) · [Operator checklist](P2_PHOTO_LOCAL_RUN.md) |
