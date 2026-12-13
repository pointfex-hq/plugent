# ফেজ ৩ · Meta Channels, Unified Inbox ও Human Handoff

> **Future channel scope.** [Current team status](../docs/team/STATUS.md#start-here) · [Remaining Phase 2 plan](phase-2-remaining.md) · [Open issues](../docs/team/OPEN_ISSUES.md)

**Earlier checkpoint.** Local Test Chat waiting and suppression are verified. Live Meta send/receive, staff notifications, and takeover still need channel evidence. T2 supplies settings and T8 covers burst grouping after channel deduplication. [Architecture](../docs/team/ARCHITECTURE_OVERVIEW.md) · [Team status](../docs/team/STATUS.md) · [Next tickets](../docs/team/OPEN_ISSUES.md#next-tickets-in-dependency-order).

**Requirements baseline:** [Plugent Main SRS by Team Pointfex](<Plugent Main SRS by Team Pointfex.md>). Check in-scope SRS IDs and acceptance evidence before marking a phase, MVP or handoff complete.

**Cleanup due for Phase 3:** A owns C07 before the first shared deployment and C08 for Meta access. D owns C06 (status links), B checks signatures and isolation, and C proves handoff and retry behavior. Record evidence per channel. [Cleanup report](README.md#cleanup-report-and-release-decisions) · [Team handoffs and PR workflow](team-workflow.md)

**SRS acceptance for this phase.** Verify FR-06, live enable/disable and Test Chat under FR-08, FR-09, channel rendering under FR-13, disclosure under FR-16, FR-36 and FR-39–41. Complete the channel portions of AC-01/02 and all AC-07. Signatures, consent, window handling and safe retries apply to live messaging.

## Current review baseline

Use the validated Phase 2 Interpreter and reply contract through the channel adapter. Phase 3 owns delivery, actual staff notification and takeover. Retain SRS FR-39–41 handoff. Test waiting alerts, timed automatic return, indefinite takeover and explicit resume. A stale timer or queued AI reply must not override a newer takeover.

ক্রেতার Messenger, Instagram ও WhatsApp Cloud API message Chatwoot Inbox-এ যাবে। Plugent-এর grounded assistant উত্তর দিতে পারবে। অভিযোগ, refund বা মানুষের অনুরোধ হলে Staff দায়িত্ব নেবেন এবং ওই conversation-এ AI pause থাকবে।

**Word plan-এর scope।** §2 ও §6। Requirement থেকে ticket ও test-এর [mapping](09-requirements-traceability.md) দেখুন।

**শুরুর শর্ত।** ফেজ ২ পাস, Phase 1 Account ও membership contract কার্যকর, Meta webhook signatures ও HTTPS endpoint প্রস্তুত, Meta test assets আছে। Business verification, Tech Provider access, App Review/Advanced Access ও per-channel অনুমতি A বর্তমান Meta dashboard থেকে মিলিয়ে নেবেন। Internal test asset ও external pilot access evidence আলাদা রাখুন।

## কাজের ক্রম

| কাজ | নির্ভরতা | Owner | deliverable ও প্রমাণ |
| --- | --- | --- | --- |
| P3-01 · CE staging / provider setup | P1-02/03, Meta prep | A | Pinned release, webhook setup, app roles এবং approved scopes। একটি test channel-এ manual receive/reply। পরে বাকি দুই channel। |
| P3-02 · Identity, security ও event store | P1-06/07, P3-01 contract | B + C | Native Account/inbox/conversation identity, provider signature check, durable event dedup, retry, redacted event log ও account isolation। |
| P3-03 · AgentBot adapter | P3-02, P2-03 | C | Incoming customer event থেকে assistant call, Chatwoot outbound message, delivery status, attachment policy ও disable। যে channel-এর test access আগে প্রস্তুত, সেটি দিয়ে end to end শুরু। |
| P3-04 · Handoff এবং waiting | P3-02/03 | C + D, B reviews | Pause, resume, audit log, Staff escalation, send-before-state check এবং channel window state। |
| P3-05 · Guided connect ও Inbox access | P3-01, P1-03 | D + A | Native account session, Owner channel setup/reauthorization এবং Inbox-এ history/assignment/manual response। |
| P3-06 · Provider E2E ও recovery | সব, provider approvals | A + D | দুই demo account ও তিন channel-এ send/receive, status, product image, staff takeover, expiry ও disconnect/reconnect। |

## Event ও handoff flow

1. Chatwoot-এর native provider controller/worker দিয়ে incoming webhook গ্রহণ, signature verification ও message creation চালান। Rails-এর persisted incoming message থেকে Account, Inbox ও Conversation resolve করে internal job enqueue করুন। Account থেকে scope আসে। Same-process Rails bridge প্রস্তাব। AgentBot HTTP callback বেছে নিলে secret, raw body/timestamp signature, durable enqueue, fast 2xx ও release retry semantics যাচাই করুন। Duplicate events/jobs-এর key account ও message identity-তে বাঁধুন।
2. Worker শুধু incoming customer message থেকে public AI reply তৈরি করবে। Bot-এর outgoing message, private note বা activity event নিজে আরেক AI reply trigger করবে না। Human reply ও assignment event handoff state দেখার কাজে লাগতে পারে। Conversation ও contact identifier account/channel context-সহ রাখুন। একই contact নাম দিয়ে দুই channel merge করবেন না।
3. AI reply-এর আগে বর্তমান channel policy, consent যেখানে প্রযোজ্য, assistant enabled, business mapping ও conversation state দেখুন। AI output persist/enqueue করার সময় state/version দেখে claim করুন এবং provider dispatch-এর ঠিক আগে পুনরায় যাচাই করুন। Takeover ও reply claim-এর order একই conversation-এর জন্য serialize করুন। Pending job পুরনো হলে drop। Chatwoot timeout-এর পরে provider success অনিশ্চিত থাকলে existing message reconcile করে তারপর retry decision নিন।
4. **Conversation state.** AI-active conversations pause on takeover. Staff can resume immediately, set automatic return or keep human control indefinitely. Persist the takeover version and deadline. An expiry job must recheck both before resuming AI. Keep the provider dispatch recheck from step 3.
5. Unified Inbox-এর conversations, history, assignment ও staff replies Chatwoot-এ থাকবে। একই Chatwoot login/session ও membership দিয়ে user অনুমোদিত Account-এর Inbox-এ ঢুকবেন। Messaging-window UI channel-specific। WhatsApp approved templates এবং Messenger/Instagram human tags নিজের provider rules মেনে চলে।

Public staging rollout-এ DEP-02 ও CE-03-এর real messages এবং Chatwoot Hub ছাড়াই smoke evidence জুড়ুন। [Deployment gates](08-ai-voice-and-deployment.md) · [CE boundary](07-community-edition-independence.md)

Group related attachment bursts only after event deduplication and scoped settings are in place. Treat a group as one logical turn. Test three rapid photos, duplicate events, a separate text turn, and staff takeover during grouping. [T8 and prerequisites](../docs/team/OPEN_ISSUES.md#next-tickets-in-dependency-order)

## Exit evidence

- [ ] Messenger Page, Instagram professional connection এবং official WhatsApp Cloud account থেকে real test customer send/receive ও human reply দেখানো হয়। Status/media capability প্রতি channel-এ লিখিত।
- [ ] Wrong account/inbox, invalid provider signature, duplicate events, bot loop, restart/retry এবং model slow response tests পাস। দুই account-এর history, webhook কাজ ও staff access আলাদা।
- [ ] Takeover-এ queued AI reply suppress হয়। Manual resume, human message, reopened case ও out-of-window আচরণ পরীক্ষা করা হয়। Bot disabled হলে staff workflow সচল।
- [ ] Pilot businesses-এর channel approval/permissions প্রমাণ আছে। যদি কোনো channel review-তে থাকে, ওই channel ও পূর্ণ phase exit pending দেখান। Sandbox evidence আলাদা রাখুন।

**ফেজ ৪ handoff।** Account context rules, provider event schema, conversation controls, reconnect guide এবং text/image/document/window capability matrix দিন। A ও D প্রতিটি channel-এর real message IDs ও delivery evidence রাখবেন।
