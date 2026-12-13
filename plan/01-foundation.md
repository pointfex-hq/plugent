# Phase 1 execution roadmap for four members

> **Foundation record.** [Current team status](../docs/team/STATUS.md#start-here) · [Remaining Phase 2 plan](phase-2-remaining.md) · [Open issues](../docs/team/OPEN_ISSUES.md)

**Earlier checkpoint.** Gate 1 Go is recorded at `cbdff1f`. The catalogue and tenant flows have local evidence and an independent connected browser run at `c0f41cc`. A still needs named contract approvals, staging evidence, and an accepted integration SHA. [Architecture](../docs/team/ARCHITECTURE_OVERVIEW.md) · [Team status](../docs/team/STATUS.md) · [Next tickets](../docs/team/OPEN_ISSUES.md#next-tickets-in-dependency-order).

**Requirements baseline:** [Plugent Main SRS by Team Pointfex](<Plugent Main SRS by Team Pointfex.md>). Check in-scope SRS IDs and acceptance evidence before marking a phase, MVP or handoff complete.

**Cleanup due for Phase 1:** A owns C01 (build revision), C owns C02 (Hub tests), D owns C03 (onboarding, mail and UI), and B owns C04 (compatibility and notices). Verify on the integrated catalogue build. [Cleanup report](README.md#cleanup-report-and-release-decisions) · [Team handoffs and PR workflow](team-workflow.md)

**SRS acceptance for this phase.** Verify FR-01–05, the Phase 1 settings in FR-07, catalogue and knowledge management in FR-38, applicable FR-43 roles and NFR-07/08. Demonstrate the four-step setup and tenant checks. Channel connection, live enablement and full AC-01 are completed in later phases.

## Phase 1 handoff for the four team members

Start from the [scope changes](README.md), [Gate 1 reproduction](gate-1/README.md), [first-slice contract](gate-1/API-DB-SIGNOFF.md), and [system design](10-phase-1-system-design.md). The independent Gate 1 run passed and the [decision log](gate-1/GO-NO-GO.md) records Go. Record the outstanding Phase 1 sign-offs, staging result and reviewed integration SHA. Phase 1 contract decisions belong to Phase 1. Assign one actual name to each track before assigning work. The historic draft lists more names than the four tracks, so the lead records assignments and availability.

| Track | Start and implementation order | Handoff and evidence |
| --- | --- | --- |
| A · Lead and release | Use the recorded Gate 1 result. Collect Phase 1 track decisions and verify the first-slice contract before integration. Prepare synthetic fixtures for two Owners, Staff and an outsider, plus six template examples and Bangla CSV files. Prepare Meta test assets in parallel. Run the thin-slice review before broadening scope. | Publish commit and image IDs, safe environment setup, fixtures, evidence checklist and review board. At exit, gather two-business demo, restore evidence, release and rollback steps. |
| B · PostgreSQL, authorization and media | Approve identity first. Define migrations, migration/runtime ownership, Account-derived tenant context and forced RLS. Add scoped keys and constraints, then prove context resets after transactions and pooled requests. After first slice, add variants and private media access and lifecycle. | Give C migration names, safe transaction interface and database fixtures. Demonstrate own-account read/write as appropriate, Staff write denial, other-account and no-context denial, and restricted runtime privileges. Give D the media URL and permission contract through C. |
| C · Rails API and domain | Freeze path, payload, error format and sample response with B/D. Implement create/list using B's tenant context and policy. Add catalogue updates, variants and knowledge/settings. Then implement wizard persistence and CSV validate/preview/confirm with row errors and retry behavior. | Give D fixtures early and stable endpoints as they land. Provide request tests for Owner, Staff and outsiders, request validation, duplicate SKU and private media. Demo correct BDT values and repeated import confirmation without duplicates. |
| D · Vue dashboard and browser QA | Define desktop and 360 px test cases with C. Build create/list against shared fixtures, including empty, error and role-denied states. Switch to live API after C hands it off. Extend to wizard, templates, knowledge, private images and CSV. | Capture desktop and narrow viewport evidence. Test resume, validation feedback, preview and confirm, account switching, no stale account UI and Staff restrictions. Report expected versus actual results to A. |

**Working sequence.** After contract freeze, B builds tenant context and schema, D works against fixtures, and A prepares inputs. C integrates as soon as B's interface is ready. D switches the same screen to the real API. Review one real Owner create/list, Staff write denial and outsider denial before beginning the rest. For overlapping work, record the owner of shared routes, policies and migrations on the ticket.

**Handoff format.** Each ticket names the lead and reviewer, links the approved contract and dependencies, states expected behavior from the Owner/Staff perspective, and supplies safe reproduction steps. Include branch and commit, changed interfaces, fixture expectations, tests run, and open failures. When an interface changes, B, C and D update the shared fixture together. Agents can use this format for review and task context. Calendar estimates do not replace exit evidence.

Two owners on separate Chatwoot Accounts can sign up and resume setup, manage a catalogue and private knowledge, and import Bangla CSV. Staff can read authorised catalogue data and cannot change owner-only settings. The team can reproduce the CE build and demo the full flow at desktop and 360 px. Start with one product saved through the real Vue → Rails → PostgreSQL path.

Plan inputs are the Word document §§3–20 and later Chatwoot CE decisions. [Requirements map](09-requirements-traceability.md) · [System design and API/data draft](10-phase-1-system-design.md) · [Independent review and tests](11-phase-1-design-review.md)

## Four members and handoffs

| Member | Owns | Delivers to | Reviews and QA |
| --- | --- | --- | --- |
| **A · Lead, infrastructure and release** | Pinned CE, branch/CI, staging, provider preparation, source/license audit, release, fixtures and acceptance coordination | B/C/D get the same bootable commit, credentials through secure channels, two-account seeds, six template example datasets and staging fixture set | Runs release checklist and independent CE/HUB/restore and demo evidence. No production feature queue for A by default. |
| **B · Database, access and media** | Migrations, DB roles, RLS and tenant context, membership, indexes, exact BDT rules, media reservation/finalize/private read | C gets context and query contracts, media service and DB fixtures. A gets migration/restore steps and least-privilege test evidence. | Reviews C access/data writes. Owns Postgres/pool/attachment and lifecycle coverage. |
| **C · Rails API and domain** | JSON contract, catalogue/variants, knowledge/settings, wizard persistence, CSV preview/confirm and typed errors | D gets reviewed OpenAPI/contracts or canonical JSON fixtures early and working endpoints incrementally. A gets exact backend test output. | Reviews B interfaces and D wiring; owns request tests and import regressions. B implements media internals; A owns fixture prep. |
| **D · Vue dashboard and browser** | Responsive wizard and product screens, templates, APIs, private image preview, CSV UI, account switch/reset state, desktop/mobile E2E | C gets mock/client behavior feedback; A gets real browser evidence and demo script | Owns component and browser tests. A cross-checks the release demo. |

A–D are role labels. Put actual names and availability on the board on day 1. One lead per ticket. Contributors shown below are available by coordination, not implied extra capacity. Shared migrations/routes/policies have one editor per PR.

## Dependency map

```mermaid
flowchart LR
  Boot["A: CE boot + B: native DB role proof"] --> G1["Gate 1: independent rerun passed"]
  G1 --> DB["B: tenant-safe catalogue DB and access context"]
  G1 --> UI["D: Vue forms against frozen mocks"]
  G1 --> Seed["A: templates and two-account fixtures"]
  DB --> API["C: real create/list API"]
  API --> Slice["D wires real API; A checks first product"]
  UI --> Slice
  Seed --> Slice
  Slice --> Full["B media/variants; C knowledge/CSV; D wizard"]
  Full --> Release["A: two-business release gate"]
```

Hard handoffs are Gate 1 → verified B context/schema + C contract → first real create/list → full features → two-tenant end-to-end → release. D can build against frozen fixtures while B/C implement. A can pursue Meta verification without blocking this work. C can write contract and parser tests with fixture adapters, but feature code depends on the agreed tenant design and final integration depends on B's real DB context. B can prototype and test media separately using the agreed account/item contract. CSV confirmation waits on the final normalized SKU and template rules.

## Original ten-day Phase 1 planning estimate

This is the Word plan's **target**, assuming four members available throughout. Days 1–2 and 9–10 consume up to 16 of 40 gross member-days for baseline/integration work. The two middle waves have 24 gross member-days. Protect about one of the six middle days per member for review and blockers; plan at most about 20 feature member-days, with about 5 each. C is the critical capacity risk. If integration is blocked or C exceeds capacity, re-estimate based on the first slice, split implementation work with qualified help, or move the date. Product and safety acceptance stay the same.

### Wave 0 · Days 1–2 · Startup and contract freeze

| ID | Lead | Needs | Deliverable and receiver |
| --- | --- | --- | --- |
| P1-01 | A | None | Pin proposed `v4.20.3` source/core license, origin/upstream and team-owned CE image plan. A/B record Git SHA and the 48-hour start. |
| P1-02 | A | P1-01 | Reproducible Rails/Vue/Postgres/Redis/Sidekiq startup, dev mail handling and second-member run. B provides runtime role/environment notes. |
| P1-03 | B | P1-02 | Signup, confirm/reset, fresh and seeded accounts, roles, test inbox conversation. Prove per-account sequence changes and empty disposable account deletion using the **proposed runtime role**. Record tested shared cleanup or the pilot gate for accounts with Plugent data. Record the RLS/JWT decision for A. |
| P1-04 | C | P1-01 | Contract draft early for B/D, then A freezes after P1-03. DB fields, tenant policy, template and CSV rules, metadata/status/error examples, images and optimistic revisions. D/A contribute fixtures. |
| P1-05 | A | None | Meta portfolio/app roles/assets, current verification steps and blockers, with no live-channel dependency for Phase 1. |

**Gate 1 and Phase 1 entry.** The independent pass and Go are recorded. B/C/D record their review of the tenant design, API shapes and fixtures before integration.

### Wave 1 · Days 3–5 · First end-to-end product

| ID | Lead | Needs | Deliverable and receiver |
| --- | --- | --- | --- |
| P1-06 | B | Gate 1 | Account-scoped setup record and catalogue migration, verified DB runtime context, two-account fixture and access matrix. Share schema revision and real route role-test evidence with C. |
| P1-07 | C | P1-06 | Real create/list endpoints and request specs; schema errors, SKU behavior, nonmember and Staff denial. Give D working fixture account/endpoint. |
| P1-08 | D | Gate 1 contract; P1-07 to switch live | Product add and list on mock, then plug in real API. Integrates after C publishes ready endpoint; account switching and stale responses covered. |
| P1-09 | A | P1-06, P1-07, P1-08 | Teams demo Owner A create/list, Owner B read/write denied, Staff write denied. Capture browser and backend evidence. |

### Wave 2 · Days 6–8 · Complete the Phase 1 flow

| ID | Lead | Needs | Deliverable and receiver |
| --- | --- | --- | --- |
| P1-10 | B | P1-06, P1-09 | Variant/item constraints and media service with private read and cleanup. Review the local candidate's bounded PostgreSQL image storage before release. C owns API wrappers, item edit/hide/remove and readiness response. D gets authorized media client behavior. |
| P1-11 | A | Gate 1 contract | Six documented template definitions and Excel-ready sample files validated with C/D. C exposes definitions and D renders them. This can start in Wave 1. |
| P1-12 | C | P1-06, P1-09, Gate 1 contract | Knowledge/settings and wizard state, revision handling and backend auth. D integrates these as soon as each endpoint is available. |
| P1-13 | C | P1-07, P1-09, P1-11, final SKU/template contract | Import template/preview/confirm with replay and concurrent conflict evidence. B reviews transactional writes. A supplies raw and edge-case fixture CSVs. D owns preview and recovery screens. |
| P1-14 | D | Gate 1 contract; P1-10, P1-11, P1-12, P1-13 for final live test | Complete responsive flow, four saved steps and honest future-phase placeholders. Unit/component work starts against mocks. Run desktop and 360 px after wiring. |

### Wave 3 · Days 9–10 · Release and handoff

| ID | Lead | Needs | Deliverable and receiver |
| --- | --- | --- | --- |
| P1-15 | A | P1-09, P1-10, P1-11, P1-12, P1-13, P1-14 | Both business flows live on staging, Phase 1 acceptance checks, CE-only image, Hub outage and coordinated media/DB restore evidence. B/C/D sign relevant test output. Release PR, exact SHA and proposed `v0.1-phase1-mvp` tag after acceptance. |

## Release checklist

- [ ] Native sign-up/confirmation/reset and account switching work with the final web and worker credentials. No SaaS or paid Chatwoot feature is required.
- [ ] Each of two Owners completes Wizard and refresh/resume, creates/edits/hides an item, adds images/variant and active FAQ, and completes Bangla Excel CSV round trip. Six templates exist. Readiness flags missing data without blocking valid quote-based services.
- [ ] Backend API and real PostgreSQL roles prove cross-account denial, Staff write denial, media authorization, account-context reuse and lifecycle. No Step 1–4 screen depends on mock responses.
- [ ] Concurrent confirms, lost response/retry, rollback, conflicting SKU, stale tab and private media cleanup all have recorded outcomes. Confirmed import never duplicates records. See [acceptance evidence](11-phase-1-design-review.md).
- [ ] Desktop and 360 px test plus lint/build/test output, app ready/worker fresh DB and restore evidence, planned Meta status and zero unresolved release blockers. Future AI/channel controls show Coming Soon.
- [ ] Record exact image/commit, DB migration version, artifact links, owner and known limits. Phase 2 gets account-scoped catalogue/knowledge interfaces and fixtures, approved role/DB contract, private-media contract and capabilities/limitations.

**Board convention:** A lead moves tickets after evidence; dependencies marked ready by the producer and acknowledged by the consumer. Review the build on the SHA that produced the evidence. Keep actual effort and blockers visible at each handoff.
