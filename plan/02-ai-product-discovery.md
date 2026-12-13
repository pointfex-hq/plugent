# ফেজ ২ · AI Sales Assistant ও Product Discovery

For remaining work use the [v4 engineering plan](phase-2-improvements/README.md). Earlier design targets below are background where they differ.

> **Phase 2 scope and original work breakdown.** [Current team status](../docs/team/STATUS.md#start-here) · [Remaining Phase 2 plan](phase-2-remaining.md) · [Open issues](../docs/team/OPEN_ISSUES.md)

**Earlier checkpoint.** The local candidate at `92187e0` passed the fresh fictional evaluation and the ordinary regression. The historical reserved run scored 42/48. Commit `0a289be` covered the booking, service-price and staff-request misses with new regression cases. Team photo, language and deployment acceptance remains open. [Earlier evidence](evidence/phase2-answer-quality/fresh-evaluation.md#phase-2-freeze) · [Open checks](../docs/team/OPEN_ISSUES.md#phase-2-freeze)

**Requirements baseline:** [Plugent Main SRS by Team Pointfex](<Plugent Main SRS by Team Pointfex.md>). Check in-scope SRS IDs and acceptance evidence before marking a phase, MVP or handoff complete.

**Cleanup due for Phase 2:** C owns C05 (Plugent assistant and configurable provider fallback). B checks tenant retrieval, D checks Test Chat and A reviews provider access and usage before accepting the demo. [Cleanup report](README.md#cleanup-report-and-release-decisions) · [Team handoffs and PR workflow](team-workflow.md)

**SRS acceptance for this phase.** Verify dashboard Test Chat and its safe preview under FR-08, grounded multilingual behavior under FR-10–16 where applicable, FR-17–20, FR-25 and FR-27. Record AC-03/04 and grounded-answer evidence toward AC-02. Full three-channel delivery belongs to Phase 3.

## Current scope for review

Deliver a grounded Plugent assistant in dashboard Test Chat first. Retain catalogue photo matching and in-catalogue suggestions. Virtual try-on is dropped. Use request-scoped verified tools, a provider adapter and a frozen multilingual evaluation set before integrating real channels. [Scope decisions](README.md) · [SRS changes](09-requirements-traceability.md)

Owner Dashboard Test Chat-এ বাংলা, ইংরেজি ও Banglish দিয়ে প্রশ্ন ও ছবি পাঠাতে পারবেন। ফল আসবে নিজের দোকানের সক্রিয় FAQ এবং visible catalogue থেকে। একই assistant interface ফেজ ৩-এ live messaging adapter ব্যবহার করবে।

**Word plan-এর scope।** `1.2, `2, `8.1 ও `8.5। Requirement থেকে ticket ও test-এর [mapping](09-requirements-traceability.md) দেখুন।

**শুরুর শর্ত।** ফেজ ১ acceptance pass, seeded দুই tenant, stable SKU/variant, image access ও knowledge API। C Rails-based custom assistant ও provider নির্বাচন করবেন। PostgreSQL pgvector photo retrieval-এর প্রস্তাব। Supported model ID, language quality, embedding dimension, quota, region ও data controls contract-এ লিখুন। Existing Chatwoot router কাজে লাগলে selected release এবং CE path-এ যাচাই করুন। Plugent release নিজস্ব assistant চালাবে। Captain ও paid AI dependencies থাকবে না।

## কাজ ও নির্ভরতা

নিচের দিনগুলো কাজের ক্রম বোঝাতে প্রস্তাবিত। ফেজ ১-এর delivery speed দেখে calendar স্থির করুন।

| কাজ | সময় | Owner | deliverable ও প্রমাণ |
| --- | --- | --- | --- |
| P2-01 · Assistant contract ও evaluation | দিন ১–২ | C + D, B reviews | Backend input/output, language policy, allowed tools, answer/disclosure/fallback, ৩ ভাষার frozen test prompts ও দুই tenant fixture। |
| P2-02 · Retrieval ও indexing | দিন ২–৫, P2-01 | B + C | Tenant-scoped active knowledge ও visible catalogue retrieval। Exact SKU match, normalized name, scoped PostgreSQL title/body retrieval ও reindex lifecycle। Source revision ও stale/hidden exclusion test। |
| P2-03 · Grounded reply | দিন ৩–৬, P2-01, mock P2-02 | C | Rails service ও Sidekiq job-এর মাধ্যমে ছোট workflow। Bounded memory, read-only tenant tools, ≤৫ suggestions, metadata এবং usage telemetry। Real data tool run ও fallback tests। |
| P2-04 · Photo matching | দিন ৩–৭, P2-02 index | C builds, B storage, D evaluates | Approved image upload, embeddings, tenant-filtered similarity search, threshold ও no-match fallback, top matches। একই fixture-এ known, similar ও unrelated image evaluation। |
| P2-05 · Dashboard Test Chat | দিন ৩–৮, P2-01, P2-03/04 | D | Chat transcript, photo upload, result cards, on/off state, loading/error/empty states, reset ও debug source display। Playwright on desktop/360 px। |
| P2-06 · Integrate ও demo | দিন ৮–১০ | A + all, D evaluates | Synthetic Owner Test Chat comparison, latency/usage snapshots, regression report, fallback ও rollback walkthrough। |

## Phase 2 answer-quality follow-up

The follow-up extends **P2-03** and uses **P2-05a** Owner Test Chat for preview and **P2-06** for comparison and acceptance. [Canonical design](../docs/team/ARCHITECTURE_OVERVIEW.md#phase-2-answer-quality-follow-up) · [Ordered tickets](../docs/team/OPEN_ISSUES.md#phase-2-answer-quality-tickets)

| Build order | Acceptance criteria |
| --- | --- |
| 1. T9 · Publication and source rules | Automated checks show that only approved, current, applicable knowledge from the authorized shop reaches customer context. Facts come from the designated catalogue, settings, or published source and carry a revision. |
| 2. T10 · Paste, review, publish, and title/body retrieval | An Owner can paste or dictate, review and manually publish with the model off. Verify timed-offer expiry, body matches within the applicable shop and scope, unchanged exact SKU lookup, and source revisions in Test Chat. |
| 3. T7 · Bounded model-written replies and local fallback | With the default setting off, the local path works. With the candidate enabled, each turn uses at most one model call, answers verified parts together, and asks at most one useful question. Tests exercise invalid output, quota and timeout fallback, exact facts and policy commitments, and staff priority. |
| 4. T4 · Owner Test Chat comparison | Compare against the local path on 30–50 fresh fictional multi-turn conversations across Bangla, Banglish, English, and mixed language for retail and service shops. Repeat selected difficult model cases. Record grounding, privacy and staff-routing checks, Bangla-speaking review of usefulness, tone and unnecessary clarification, and misses by interpretation, missing shop data, retrieval or wording. Keep the 152 ordinary cases and focused specs as regression gates. |

Track B owns knowledge and tenant scope. Track C owns Rails and model behavior, with T2 settings and T3 contract checks supporting the candidate. Track D owns conversation quality and the Owner Test Chat comparison. Track A approves provider access and rollout after quota, cost, and rollback review. Phase 3 owns live inbox delivery and staff handoff. Phase 4 owns confirmed orders and bookings. [Test commands](../docs/team/HOW_TO_RUN.md#ordinary-text-review)

## Assistant contract

1. Rails session ও account membership থেকে tenant নির্ধারণ করবে। Chat thread ও message context Account এবং user অনুযায়ী থাকবে। ফেজ ৩-এ persisted conversation/inbox/account থেকে tenant resolve হবে। User/model পাঠানো business ID দিয়ে scope বদলাবে না।
2. Intent অনুযায়ী allowlisted FAQ lookup, exact SKU/variant, name search, filtered recommendations বা photo search চলবে। Catalogue-এর current row থেকে দাম, stock, visibility ও variant আবার পড়ুন। Inactive knowledge ও hidden items index stale হলেও বাদ যাবে। Cross-sell কেবল প্রাসঙ্গিক এবং উপলভ্য পণ্য থেকে।
3. Assistant প্রথম উত্তরেই bot পরিচয় জানাবে। Source দুর্বল হলে জানাবে তথ্য পাওয়া যায়নি এবং ছোট clarifying question করবে। Unsafe, unsupported, provider error বা missing data-তে নির্দিষ্ট fallback। Tool output বা ক্রেতার কথাকে context হিসেবে নিন। কোনো prompt থেকে permission বাড়বে না, private FAQ বা internal settings প্রকাশ পাবে না।
4. Photo upload-এ MIME, size, storage access ও retention validate করুন। Approved item photo-র embedding version লিখুন এবং image change/hide/delete হলে index update/reconcile করুন। Link score কম হলে ছবি বদলাতে, নাম/SKU দিতে বলুন। Buyer photo logs-এ সংরক্ষণ এড়ান এবং retention freeze করুন।
5. Response envelope-এ message, language, result item IDs, source refs, confidence/fallback, trace ID ও usage metadata রাখুন। Worker reply text, card ও attachment payload আলাদা করতে পারবে। User-visible copy-তে exact stock/delivery promise business record থেকে আসবে।

Owner-এর paste/dictation → split → review → publish flow-তে Rails sensitive clauses আলাদা রাখে। Model বন্ধ থাকলেও পৃথক draft review করা যায়। Catalogue-এর বর্তমান দাম ও stock authoritative। [Knowledge intake design](../docs/team/ARCHITECTURE_OVERVIEW.md#owner-knowledge-intake) · [Desktop and mobile evidence](evidence/phase2-answer-quality/knowledge-intake-browser/README.md) · [Run guide](../docs/team/HOW_TO_RUN.md)

## Exit evidence

The frozen run has separate results for the local gates and the remaining acceptance checks. The reserved score and independent photo, language and deployment evidence still need review. [Freeze results](evidence/phase2-answer-quality/fresh-evaluation.md#phase-2-freeze) · [Teammate checks](../docs/team/HOW_TO_RUN.md#phase-2-teammate-checks)

- [ ] বাংলা, ইংরেজি, Banglish ও mixed queries frozen suite-এ বাস্তব catalogue/FAQ থেকে ঠিক তথ্য দেয়। দাম, stock বা delivery বানিয়ে বলে না। Hidden/inactive/cross-tenant result শূন্য।
- [ ] Exact SKU, name, filter, comparison, ≤৫ suggestions, active variant এবং missing data pass। এক session-এর memory অন্য user বা business-এ যায় না।
- [ ] শতভাগ scope/grounding critical cases পাস। D records independent photo top-three recall, false acceptance, no-match, latency and cost using the [frozen photo plan](../docs/team/P2-04_PHOTO_PLAN.md). Freeze the release thresholds before scoring. Record host memory and queue latency as well.
- [ ] Provider timeout ও quota-তে fallback, assistant disable ও image removal কাজ করে। ড্যাশবোর্ডে দুই tenant-এর browser ডেমো আছে।

**ফেজ ৩ handoff।** C event-to-assistant adapter contract, D evaluation set, B media retention ও service-side tenant policy, D Test Chat demo এবং A rollback switch রেকর্ড করবেন।
