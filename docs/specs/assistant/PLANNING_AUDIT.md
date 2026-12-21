# Planning audit and corrections

**Status:** Documentation review completed, revision 2, 2026-12-21. Source baseline `6b61d8e`. Continuing purpose: track why the design changed and which implementation evidence remains required. This is a review of the active planning set and its B09/B19/B21–B24/B39 interfaces, not a claim that every historical B-step or runtime failure has been audited.

| Gap found in revision 1 | Resolution in revision 2 | Proof still needed |
|---|---|---|
| Five feature specs existed only as names | S02–S06 now define contracts, dependencies, state/failure behavior, source entry points, UI and acceptance cases | Executable fixtures and implementation per spec |
| New span schema duplicated existing B21 wire contract | S01 and shared supplement reuse statement/occurrence/ref binding and define server-only TurnDecision mapping | Contract/schema compatibility tests |
| Acceptance and external delivery incorrectly appeared atomic | S02 separates pending shopping delta, confirmed transport receipt and unknown send; preserves recording-preview behavior | Crash/receipt/race tests |
| Later buyer input, lease expiry and unknown send ordering left open | Epoch fencing, persist latest intent, supersede unsent decisions, reconcile in-flight sends before dependent output | Two-worker/takeover tests |
| A semantic verifier was described as if it could prove arbitrary text perfectly | Bounded domain, deterministic checks, measured semantic coverage, protected/partial recovery and false-positive/false-negative scoring | Candidate comparison with language strata |
| Incomplete search could become a false negative or policy proof | S03 scoped coverage, cursor/full-source reads, relevance check and independent positive/negative proof rules | Late-result/exception and nonempty-irrelevant fixtures |
| Hybrid index lifecycle and publisher privilege boundary incomplete | S04 published revision events, restricted worker, generation switch, tombstones and authoritative recheck | Schema/grants and rebuild/restore tests |
| Cache key needed an evidence digest before the answer was found | S05 precomputable lookup fingerprint plus stored dependencies; fresh current-turn proof on hits | Hit/invalidation/collision tests |
| Response reuse unnecessarily depended on vector retrieval | S05 depends on strict equivalence and evidence; telemetry independent; S06 only requires S01/S02 correctness | Combined flag/bypass tests |
| Provider cached usage, retry spend and unknown sends could be conflated | S05 conservative reservation, validated cached-token range, attempt identity; S02 send reconciliation | Ledger/parser failure tests |
| No concrete local retention/deletion or backup resurrection policy | Shared defaults, opt-out/pilot prerequisites, tombstones and derived-data deletion/restore ordering | Deletion/replay/restore tests |
| Channel identity, webhook types, rendering and send-window rules underspecified | S06 authenticated binding, receipt semantics, echo/manual-reply handling, capability version and mock contract | Current provider API checks and separately authorized test channel |
| Quality metrics lacked denominators and could reward silence | Shared complete/partial/claim-error/abstention/needless-referral definitions and per-language gates | Baseline corpus manifest and paired results |
| Narrative cases were called executable; no requirement traceability | Status corrected; feature case IDs map to fixtures/tests before implementation readiness | Manifest, requirement mapping and passing tests |
| No workload or operational assumptions | Synthetic worksheet, fair admission, resource/scaling triggers and pilot RPO/RTO gate | Real measurements and deployment restore drill |
| Two foundation plans plus B-step history could drift | Entry docs and template point to one spec index/shared mapping; historical contracts remain current unless explicitly changed through tests | Implementation PR updates four entry docs and spec evidence |

## Remaining readiness gates

The design is usable as a breakdown for implementation, but is not marked implementation-ready as a whole. Next work is S01 baseline/fixture materialization on updated `dev-next`, with the existing protected preview as control. The assigned schema owner is required before S02/S04 migrations. Local retention/candidate sizes are experimental defaults. Production retention, target traffic/p95, RPO/RTO, provider/model terms and each real channel's capability/version must be supplied or verified for a pilot. No guessed production numbers or claimed live verification fill those evidence gaps.

An implementation PR records spec/case IDs, contract version, source revision, executable test paths, actual output and remaining failures. A design change updates the affected spec and shared mapping before consumers; it cannot silently invalidate an accepted fixture. Repeated failures become explicit spec amendments with rationale and paired evidence, not another broad fallback or a disabled hard guard.
