# ফেজ ২ · AI Sales Assistant ও Product Discovery

**Current checkpoint.** The 152 ordinary cases and 31 focused specs passed at `c52d8f9`. Photo matching and restore have local evidence. Phase acceptance still needs fresh fictional conversations, an independent 120 positive / 120 negative photo evaluation, and real-host latency, memory, deletion and restore evidence. See T1–T7 in the shared ticket list for the next assistant and photo changes. [Architecture](../docs/team/ARCHITECTURE_OVERVIEW.md) · [Team status](../docs/team/STATUS.md) · [Next tickets](../docs/team/OPEN_ISSUES.md#next-tickets-in-dependency-order).

**Requirements baseline:** [Plugent Main SRS by Team Pointfex](<Plugent Main SRS by Team Pointfex.md>). Check in-scope SRS IDs and acceptance evidence before marking a phase, MVP or handoff complete.

**Cleanup due for Phase 2:** C owns C05 (Plugent assistant and Gemini fallback). B checks tenant retrieval, D checks Test Chat and A reviews provider access and usage before accepting the demo. [Cleanup report](README.md#cleanup-report-and-release-decisions) · [Team handoffs and PR workflow](team-workflow.md)

**SRS acceptance for this phase.** Verify dashboard Test Chat and its safe preview under FR-08, grounded multilingual behavior under FR-10–16 where applicable, FR-17–20, FR-25 and FR-27. Record AC-03/04 and grounded-answer evidence toward AC-02. Full three-channel delivery belongs to Phase 3.

## Current scope for review

Deliver a grounded Plugent assistant in dashboard Test Chat first. Retain catalogue photo matching and in-catalogue suggestions. Virtual try-on is dropped. Use request-scoped verified tools, a provider adapter and a frozen multilingual evaluation set before integrating real channels. [Scope decisions](README.md) · [SRS changes](09-requirements-traceability.md)

Owner Dashboard Test Chat-এ বাংলা, ইংরেজি ও Banglish দিয়ে প্রশ্ন ও ছবি পাঠাতে পারবেন। ফল আসবে নিজের দোকানের সক্রিয় FAQ এবং visible catalogue থেকে। একই assistant interface ফেজ ৩-এ live messaging adapter ব্যবহার করবে।

**Word plan-এর scope।** §1.2, §2, §8.1 ও §8.5। Requirement থেকে ticket ও test-এর [mapping](09-requirements-traceability.md) দেখুন।

**শুরুর শর্ত।** ফেজ ১ acceptance pass, seeded দুই tenant, stable SKU/variant, image access ও knowledge API। C Rails-based custom assistant ও provider নির্বাচন করবেন। PostgreSQL pgvector photo retrieval-এর প্রস্তাব। Supported model ID, language quality, embedding dimension, quota, region ও data controls contract-এ লিখুন। Existing Chatwoot router কাজে লাগলে selected release এবং CE path-এ যাচাই করুন। Plugent release নিজস্ব assistant চালাবে। Captain ও paid AI dependencies থাকবে না।

## কাজ ও নির্ভরতা

নিচের দিনগুলো কাজের ক্রম বোঝাতে প্রস্তাবিত। ফেজ ১-এর delivery speed দেখে calendar স্থির করুন।

| কাজ | সময় | Owner | deliverable ও প্রমাণ |
| --- | --- | --- | --- |
| P2-01 · Assistant contract ও evaluation | দিন ১–২ | C + D, B reviews | Backend input/output, language policy, allowed tools, answer/disclosure/fallback, ৩ ভাষার frozen test prompts ও দুই tenant fixture। |
| P2-02 · Retrieval ও indexing | দিন ২–৫, P2-01 | B + C | Tenant-scoped active knowledge ও visible catalogue retrieval। Exact SKU match, normalized name, filters, lexical/semantic fallback ও reindex lifecycle। Source revision ও stale/hidden exclusion test। |
| P2-03 · Grounded reply | দিন ৩–৬, P2-01, mock P2-02 | C | Rails service ও Sidekiq job-এর মাধ্যমে ছোট workflow। Bounded memory, read-only tenant tools, ≤৫ suggestions, metadata এবং usage telemetry। Real data tool run ও fallback tests। |
| P2-04 · Photo matching | দিন ৩–৭, P2-02 index | C builds, B storage, D evaluates | Approved image upload, embeddings, tenant-filtered similarity search, threshold ও no-match fallback, top matches। একই fixture-এ known, similar ও unrelated image evaluation। |
| P2-05 · Dashboard Test Chat | দিন ৩–৮, P2-01, P2-03/04 | D | Chat transcript, photo upload, result cards, on/off state, loading/error/empty states, reset ও debug source display। Playwright on desktop/360 px। |
| P2-06 · Integrate ও demo | দিন ৮–১০ | A + all, D evaluates | Real API/model runs, latency/usage snapshots, regression report, fallback ও rollback walkthrough। |

## Phase 2 answer-quality follow-up

Extend **P2-03** through T1 (Interpreter seam), T3 (adapter contracts) and T7 (clarification behavior). Use **P2-05a** for Owner Test Chat and **P2-06** to compare the current path with the candidate. T2 and T4 govern settings and shadow rollout. C implements the typed actions and validation, B reviews tenant-scoped retrieval and approved facts, D curates fresh cases and checks Test Chat, and A records the provider and release decision.

Keep the local path for clear, grounded turns. For difficult language, evaluate a bounded interpreter that can propose the same approved read actions. The catalogue and settings provide live facts. Approved shop knowledge provides policies. Answer verified parts and ask one question if a missing field would change the answer. Update shop data for repeated policy gaps and add a new action only when there is an actual workflow to support.

Use 30–50 fresh fictional multi-turn cases across Bangla, Banglish, English and mixed language, covering retail and service shops. Compare task success, grounding, repeated questions, handoff, latency and model calls with the existing path. Preserve all ordinary text regressions, safety and tenant checks. Freeze the reserved evaluations. Phase 3 owns live delivery and staff notifications. Phase 4 owns confirmed transactions. [Interpreter design](../docs/team/ARCHITECTURE_OVERVIEW.md#interpreter-contract) · [Test commands](../docs/team/HOW_TO_RUN.md#ordinary-text-review)

## Assistant contract

1. Rails session ও account membership থেকে tenant নির্ধারণ করবে। Chat thread ও message context Account এবং user অনুযায়ী থাকবে। ফেজ ৩-এ persisted conversation/inbox/account থেকে tenant resolve হবে। User/model পাঠানো business ID দিয়ে scope বদলাবে না।
2. Intent অনুযায়ী allowlisted FAQ lookup, exact SKU/variant, name search, filtered recommendations বা photo search চলবে। Catalogue-এর current row থেকে দাম, stock, visibility ও variant আবার পড়ুন। Inactive knowledge ও hidden items index stale হলেও বাদ যাবে। Cross-sell কেবল প্রাসঙ্গিক এবং উপলভ্য পণ্য থেকে।
3. Assistant প্রথম উত্তরেই bot পরিচয় জানাবে। Source দুর্বল হলে জানাবে তথ্য পাওয়া যায়নি এবং ছোট clarifying question করবে। Unsafe, unsupported, provider error বা missing data-তে নির্দিষ্ট fallback। Tool output বা ক্রেতার কথাকে context হিসেবে নিন। কোনো prompt থেকে permission বাড়বে না, private FAQ বা internal settings প্রকাশ পাবে না।
4. Photo upload-এ MIME, size, storage access ও retention validate করুন। Approved item photo-র embedding version লিখুন এবং image change/hide/delete হলে index update/reconcile করুন। Link score কম হলে ছবি বদলাতে, নাম/SKU দিতে বলুন। Buyer photo logs-এ সংরক্ষণ এড়ান এবং retention freeze করুন।
5. Response envelope-এ message, language, result item IDs, source refs, confidence/fallback, trace ID ও usage metadata রাখুন। Worker reply text, card ও attachment payload আলাদা করতে পারবে। User-visible copy-তে exact stock/delivery promise business record থেকে আসবে।

Owner-এর Draft → Preview → Test → Publish, বাংলা glossary ও Gemini key flow পরের workflow design। বর্তমান eval commands ও evidence on the [run guide](../docs/team/HOW_TO_RUN.md). [AI-01–AI-04](08-ai-voice-and-deployment.md)

## Exit evidence

- [ ] বাংলা, ইংরেজি, Banglish ও mixed queries frozen suite-এ বাস্তব catalogue/FAQ থেকে ঠিক তথ্য দেয়। দাম, stock বা delivery বানিয়ে বলে না। Hidden/inactive/cross-tenant result শূন্য।
- [ ] Exact SKU, name, filter, comparison, ≤৫ suggestions, active variant এবং missing data pass। এক session-এর memory অন্য user বা business-এ যায় না।
- [ ] শতভাগ scope/grounding critical cases পাস। D records independent photo top-three recall, false acceptance, no-match, latency and cost using the [frozen photo plan](../docs/team/P2-04_PHOTO_PLAN.md). Freeze the release thresholds before scoring. Record host memory and queue latency as well.
- [ ] Provider timeout ও quota-তে fallback, assistant disable ও image removal কাজ করে। ড্যাশবোর্ডে দুই tenant-এর browser ডেমো আছে।

**ফেজ ৩ handoff।** C event-to-assistant adapter contract, D evaluation set, B media retention ও service-side tenant policy, D Test Chat demo এবং A rollback switch রেকর্ড করবেন।
