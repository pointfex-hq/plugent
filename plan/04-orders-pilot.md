# ফেজ ৪ · COD Orders, Receipts ও দুই ব্যবসার Pilot

> **Future transaction and pilot scope.** [Current team status](../docs/team/STATUS.md#start-here) · [Remaining Phase 2 plan](phase-2-remaining.md) · [Open issues](../docs/team/OPEN_ISSUES.md)

**Earlier checkpoint.** The order, booking and pilot flows are planned. Start from accepted channel and handoff evidence. T6 defines stock and variant revalidation at send and at confirmation. [Architecture](../docs/team/ARCHITECTURE_OVERVIEW.md) · [Team status](../docs/team/STATUS.md) · [Next tickets](../docs/team/OPEN_ISSUES.md#next-tickets-in-dependency-order).

**Requirements baseline:** [Plugent Main SRS by Team Pointfex](<Plugent Main SRS by Team Pointfex.md>). Check in-scope SRS IDs and acceptance evidence before marking a phase, MVP or handoff complete.

**Cleanup due for Phase 4:** A owns C09 for release and pilot evidence. B rechecks C04 and recovery, C verifies transaction and receipt retries, and D checks customer-visible branding and receipt amounts. Review all due rows before release. [Cleanup report](README.md#cleanup-report-and-release-decisions) · [Team handoffs and PR workflow](team-workflow.md)

**SRS acceptance for this phase.** Verify FR-28–35 and AC-05, then run the two-business pilot for AC-11 and the remaining release checks in SRS §8. When follow-up ships, FR-46/47 require channel windows, approved templates when needed, opt-in, opt-out, stop on order or booking, and audit logging. Full AC-08 evidence is conditional on the functions enabled.

## Current review baseline

The target behavior is for explicit customer confirmation to create a Pending COD order. The owner accepts it to Confirmed. Preserve the version-bound quote and test stock and booking races, receipt retries and cancellation.

ক্রেতা একই conversation-এ পণ্য অর্ডার বা সার্ভিস বুকিংয়ের তথ্য দিয়ে চূড়ান্ত মূল্য, stock বা সময় দেখে সম্মতি দেবেন। Plugent confirmation একবার commit করবে, receipt পাঠাবে এবং Owner-এর dashboard-এ ফল দেখাবে।

**Word plan-এর scope।** §2। Requirement থেকে ticket ও test-এর [mapping](09-requirements-traceability.md) দেখুন।

**শুরুর শর্ত।** ফেজ ৩-এর end-to-end paths পাস, দুই pilot ব্যবসা নির্ধারিত, product/variant ও service details প্রস্তুত, documented channel policy ও operator contact আছে।

## কাজের ক্রম

| কাজ | নির্ভরতা | Owner | deliverable ও প্রমাণ |
| --- | --- | --- | --- |
| P4-01 · Order/booking rules freeze | Pilot input, P3 handoff | A + B/C/D | Fields, BDT totals, valid COD/booking, order states ও allowed transitions, cancel/restock, slot/timezone, confirmation expiry ও pilot targets। |
| P4-02 · Transaction ও jobs | P4-01 | B + C | Draft, line snapshot, order/booking, status history, idempotency constraint, stock/slot lock, transactional outbox, receipt audit। |
| P4-03 · Chat collection ও confirmation | P4-01/02, P3-03 | C | Structured collection ও summary, confirm tool, re-quote, handoff on failure, duplicate/restart/concurrency evidence। |
| P4-04 · Receipt generation ও delivery | P4-02, P3 media matrix | C builds, D reviews specimens | বাংলা/ইংরেজি PDF, rendered QA, media fallback per channel, receipt retry delivery status। |
| P4-05 · Owner orders, bookings, timeline ও analytics | P4-01 API, P4-02 | D + C | Tenant-scoped dashboard, status history, timeline, simple counts/revenue metrics এবং account-scoped native Vue dashboard। |
| P4-06 · Staging, pilot ও report | P4-02–05 | A lead, B/C/D provide checks | Dry run, two-business pilot, restore drill, support/kill switches, sign-off ও release/rollback evidence। |

## Confirmation flow

1. Assistant product ও variant, পরিমাণ, contact, delivery address/area এবং order preferences নেয়। Service booking-এ service, চাহিদা, contact, slot ও locale। অপ্রয়োজনীয় personal data collection এড়ান। AI draft বানাবে, business rules deterministic service চালাবে।
2. Backend tenant-scoped exact price, availability, delivery charge, currency এবং variant/slot থেকে summary বানায়। Customer-এর explicit confirmation একটি draft version ও expiry-তে bound থাকবে। Customer edit বা latest price/stock change হলে updated summary ও নতুন confirmation লাগবে।
3. একটি DB transaction-এ unique idempotency key claim, item/variant rows lock করে stock validate/decrement, line/pricing snapshot ও status history write, এবং receipt/delivery job-এর outbox write। Booking confirm-এ slot বা capacity enforce করুন। একই confirm key replay-তে original result ফেরে। দুই ক্রেতা শেষ unit চাইলে একজন success, অন্যজন updated availability পাবে।
4. Follow SRS §7.8. The order starts Pending after explicit customer confirmation, then advances to Confirmed, Shipped and Delivered. Cancel eligible orders with a reason, return stock consistently and record the transition. Keep pre-confirmation drafts separate.
5. Receipt worker UTC event থেকে Asia/Dhaka সময় ও exact BDT, sender/order details এবং COD amount due বা booking terms render করবে। Bangla glyph shaping ও PDF text/layout sample visual check করুন। Messenger/WhatsApp-এ verified document support হলে PDF, Instagram-এ verified image ও short-lived signed link। Channel সীমা, consent ও windows P3 matrix থেকে যাচাই করুন। Send fail হলে receipt retry হবে, order commit অক্ষত থাকে।
6. Dashboard-এ tenant order list, item snapshot, status log, customer timeline এবং confirmed/fulfilled/cancelled counts, booked services ও COD amount-এর সংজ্ঞা লিখুন। Order value এবং আদায় হওয়া COD টাকা আলাদা দেখান। Existing Account dashboard-এ native Vue panel ও Rails policy ব্যবহার করুন।

Optional inbound voice pilot V-02/V-03 আলাদা release gate। প্রথম phone rollout-এ FAQ/product lookup ও human fallback রাখুন। [Phone voice plan](08-ai-voice-and-deployment.md)

## Pilot steps ও exit evidence

- [ ] দুই business-এর staging rehearsal, relevant role, delivery area/stock বা service slot, বাংলা/ইংরেজি receipt এবং individual channel tests সম্পন্ন।
- [ ] Valid order ও booking end to end। Confirmation replay-তে একটি order, stock একবার কমে, double-booking হয় না। Receipt পুনরায় পাঠালেও নতুন order হয় না। Stock/price change বা expired draft হলে নতুন summary।
- [ ] Cross-tenant access blocked। COD receipt BDT/quantity/delivery সঠিক। Instagram fallback ও অনুমোদিত channel file delivery আলাদা করে verify।
- [ ] Pilot Owner ও Staff dashboard/status workflow চালিয়ে দেখেন। Test IDs, error rate, delivery success, handoff counts, latency ও corrective actions লিখে agreed targets-এর সঙ্গে তুলনা করুন।
- [ ] Team Lead ও দুই pilot business sign-off। Incident contact, monitoring, DB backup/restore evidence, release commit এবং rollback report আছে। AI/ordering switch off করলে Staff পূর্বের confirmed order দেখতে ও গ্রাহককে manual reply দিতে পারেন।

**Pilot handoff।** A outcome ও known limitations শেয়ার করবেন। B/C stock/slot ও event reconciliation runbook, D Owner guide, C receipt specimens ও test matrix হস্তান্তর করবেন।
