# Phase 1 first-slice API and database contract

**Requirements baseline:** [Plugent Main SRS by Team Pointfex](<../Plugent Main SRS by Team Pointfex.md>). Check in-scope SRS IDs and acceptance evidence before marking a phase, MVP or handoff complete.

**Current Gate 1 rule.** Gate 1 becomes Go when one other team member completes and records a clean run of the exact published review commit. Record the runner, date, commit, image ID and walkthrough results. Phase 1 contract decisions belong to Phase 1.

The working contract uses native Account membership, Rails authorization and PostgreSQL RLS for new Plugent tables. A/B jointly approve the departure from the draft SRS authentication stack and the limited runtime permission required for native display sequences. C approves requests, results and errors. D approves mocks and the Phase 1 browser acceptance matrix. Record any conditions in the corresponding row.

**Phase 1 contract review.** The requester selected native Chatwoot login plus PostgreSQL RLS. The proposed first-slice contract below records the Word plan §7.4 adaptation for A/B to approve.

## Contract to approve

| Area | First-slice behavior to freeze |
| --- | --- |
| Identity | One business is one native Chatwoot Account. A current native Administrator is the Phase 1 Owner. Staff can read the same account's catalogue and cannot write. Anonymous clients, other accounts and bot/integration credentials cannot use the Plugent human endpoints. |
| API | `GET /api/v1/accounts/:account_id/plugent/catalogue` lists scoped items with cursor pagination and returns 200. `POST` at the same path creates an item and returns 201. Backend derives `account_id` from verified path membership. Request body never assigns tenancy, role or editor. |
| API errors | 401 missing/invalid authentication, 403 current membership lacks write role, 404 absent/outside-account resource without revealing existence, 409 duplicate normalized SKU, and 422 invalid fields. Error envelope `{"error":{"code":"...","message":"...","fields":[]}}`. Native Chatwoot routes have separate status semantics. |
| First-slice storage | Separate `plugent.catalogue_items` proposed, with `id`, `account_id`, `kind`, `name`, `sku`, normalized SKU, `price_mode`, `price_bdt`, `stock`, visibility/status, `revision` and UTC timestamps. FK to the actual Accounts table. Unique nonempty normalized SKU per account. Archived items stay out of normal lists and keep their SKU reserved. |
| Money and stock | BDT DB type `NUMERIC(12,2)`, API decimal string; more than two fractional digits rejected before persistence. Fixed price is nonnegative and required. Quote has null price. Stock is a nonnegative integer when tracked; null means not tracked. |
| Database access | Migration role owns Plugent tables; runtime is a separate non-owner role without SUPERUSER or BYPASSRLS. Enable and force RLS on tenant-owned Plugent tables. After native Rails membership/version checks, use a top-level transaction on the same checked-out connection with server-derived account/actor context. Enforce context and action permissions on reads and writes through membership checks and WITH CHECK. Missing/foreign context denies. Keep the live sandbox grant to create native sequences separate from ownership or CREATE in Plugent schema. |
| Release evidence | Backend shows Owner A create/read, Staff read and write-denial, Owner B read/write denial across accounts, absent context after commit and rollback, and the same behavior in real browser clients. The live RLS prototype validated the policy shape on actual Owner memberships; the catalogue feature has still to implement it. |

The authenticated JWT prescription in Word §7.4 is adapted to **native Chatwoot identity plus verified Rails account context and PostgreSQL RLS**. This preserves the tenant isolation goal. It is not a claim that the system uses the original JWT mechanism. The requester chose this architecture; A/B record the adaptation as the authoritative Phase 1 contract.

### B → C → D handoff fixture

Request, with the native dashboard credentials and Account A URL:

```json
{"kind":"product","name":"Cotton shirt","sku":"SHIRT-001","price_mode":"fixed","price_bdt":"650.00","stock":4}
```

Expected HTTP 201 (example ID):

```json
{"data":{"id":101,"kind":"product","name":"Cotton shirt","sku":"SHIRT-001","price_mode":"fixed","price_bdt":"650.00","stock":4,"revision":1}}
```

Expected list HTTP 200: `{"data":[<same item>],"meta":{"next_cursor":null}}`. Another Account's credentials on the Account A URL have no access. The [Phase 1 system design](../10-phase-1-system-design.md) carries later setup, media, knowledge and CSV contract details. This freeze targets the first create/list slice and its tenant boundary.

## Phase 1 contract review record

| Track | Records | Name / date / accepted or changes |
| --- | --- | --- |
| A · Lead | source-rerun evidence, release hold/Go, and requirement adaptation | Pending |
| B · DB/security | schema, RLS/runtime role and isolation acceptance | Pending |
| C · Rails API | endpoint payloads, errors, validation and ownership handoff | Pending |
| D · Vue/browser | mock fixture compatibility and real flow acceptance checkpoints | Pending |

The original sandbox and source-built replica passed the native Inbox isolation and restricted runtime DB checks. The original sandbox also passed the disposable RLS prototype. The first-slice catalogue implementation and its acceptance checks are future Phase 1 work. The submitted build transcript and the repository review record contain no named approvals. [Gate 1 evidence](GO-NO-GO.md) · [Repository review](https://github.com/pointfex-hq/plugent/pull/1)
