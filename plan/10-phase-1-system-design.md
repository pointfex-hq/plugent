# Phase 1 system design

> **Phase 1 design baseline.** [Current team status](../docs/team/STATUS.md#start-here) · [Remaining Phase 2 plan](phase-2-remaining.md) · [Open issues](../docs/team/OPEN_ISSUES.md)

**Requirements baseline:** [Plugent Main SRS by Team Pointfex](<Plugent Main SRS by Team Pointfex.md>). Check in-scope SRS IDs and acceptance evidence before marking a phase, MVP or handoff complete.

## Current review baseline

Build from the checked-in PlugentBrain tree using the [local Gate 1 guide](gate-1/README.md). The first slice uses native Account membership and PostgreSQL RLS for new tenant tables. Gate 1 Go is recorded at `cbdff1f`. A/B record first-slice contract approval during Phase 1. [Architecture](../docs/team/ARCHITECTURE_OVERVIEW.md) · [Team status](../docs/team/STATUS.md) · [Next tickets](../docs/team/OPEN_ISSUES.md#next-tickets-in-dependency-order). See the [track handoff](01-foundation.md).

**Status:** Review draft for the four-member team. This design extends the pinned Chatwoot Community Edition fork in one Rails application. It keeps the outcome from the [Word requirements map](09-requirements-traceability.md): two independent businesses can sign in, resume setup, manage their catalogue and private knowledge, and import Bangla CSV without access crossing accounts.

## Scope and boundaries

- **In scope:** Native signup/session/reset (explicitly enable signup in the intended environment and verify SMTP; audit optional branding enrichment); existing Account and AccountUser membership; Owner/Staff access; four-step setup; six business templates; product/service CRUD, variants, visibility and readiness; private catalogue pictures; Bangla CSV preview and confirm; FAQs, policy, hours, delivery, and assistant preferences; desktop and 360 px.
- **Foundation work:** Team-owned CE build and staging; one source baseline; security and restore evidence; Meta admin preparation in parallel. The native Inbox smoke verifies the baseline. Plugent live channel integration remains Phase 3.
- **Later phases:** AI inference, product photo search, live messaging, calling, orders, bookings and payment. Phase 1 stores source data and settings for those features. No Enterprise dependency, paid Chatwoot activation, or Gemini key needed for Phase 1.
- **Contract to review before implementing the first Phase 1 slice:** Native Rails identity and a PostgreSQL RLS layer on new business-owned tables. Word §7.4 also specifies user JWT. Native session/DB context is a deviation from that authentication prescription. A and B record the Phase 1 contract decision. Until decided, team can do baseline/source work and contract-backed mock work. The production tenant data path and Phase 1 release remain gated.

## Logical architecture and deployment

```mermaid
flowchart LR
  O["Owner / Staff browser"] -->|"HTTPS + native session"| W["Rails web serves Vue"]
  W --> A["Account membership + Plugent action policy"]
  A --> S["Setup / Catalogue / Knowledge / CSV"]
  S -->|"Account + actor scoped transaction"| P[("PostgreSQL: core + Plugent tables")]
  S -->|"Revocable authorized media route"| M[("Private object store")]
  S -->|"Cleanup or reconciliation after commit"| J["Sidekiq, Redis"]
  J --> P
  J --> M
  W --> E["SMTP: signup and password reset"]
```

One staging application environment, one PostgreSQL DB and private bucket per environment. Rails web and Sidekiq run the same pinned CE image digest built from the team fork. Separate DB owner/migration and runtime credentials. Run migrations as a deploy step, then start web and workers with the runtime role. Pinned Chatwoot creates and drops per-account display sequences using DB triggers. Gate 1 must exercise the native lifecycle with the exact proposed app role. Preserve core sequence functionality via verified least privileges or a narrow native DB function, while Plugent tables remain owned by the migrator. A passing boot or seeded sign-in alone cannot prove these rights. Staging uses a different database, bucket, queue namespace and credentials from production. A smoke checks HTTPS and sign-in, migration version, live DB query, worker heartbeat/job and a test media read. `/health` is the existing process health endpoint, so add readiness checks to the deploy smoke rather than inferring them from it. Supabase may supply PostgreSQL or a compatible object store if the selected tier passes role permissions, extension, pool, and restore tests. Confirmed app hosting is still needed.

## Tenant identity, roles and DB isolation

| Action | Owner (current Account Administrator) | Staff (current Account Agent) | Outsider or unauthenticated |
| --- | --- | --- | --- |
| View/modify setup, settings, private knowledge | Read/write | Denied by default for Phase 1 | Denied |
| View catalogue, its item media and templates | Allowed if current membership | Same account read only, proposed | Denied |
| Catalogue, variants, media changes, CSV preview/confirm | Allowed | Denied | Denied |
| Membership changes | Existing owner/admin path, audited during Gate 1 | Denied | Denied |

Reuse native AccountBuilder signup and email confirmation plus existing AccountUser uniqueness and role enum. Keep Plugent setup state in a separate unique-per-Account row. Seed or lazily initialize it idempotently for already existing Accounts; native onboarding can update its own attributes independently. Every current Administrator of that Account is an Owner for Phase 1. Resolve current user and current membership before every Plugent request. A native account base also handles bot/token identities. Add an explicit human dashboard identity requirement for these endpoints so an account-bound bot cannot use member-only routes. Resolved `account_id` is server supplied on writes and reads. Invalid session returns 401, member role denial 403, missing or outside-account resources 404 without revealing existence. A/B/C trace legacy account and member controllers, including alternate entry points that remove or demote admins. Proposed Phase 1 rule: at least one current administrator through the supported management path; disable conflicting UI and close any remaining write path server-side, or document an intentional support recovery flow at Gate 1.

**DB path:** Enable and force RLS for new tenant tables. Services query explicit account scopes in addition to policy. A transactional helper uses the connection checked out for that work and sets request-local verified actor/account values at the top-level tenant transaction, for reads as well as writes. An absent or stale context denies. Membership check stays nonrecursive using existing AccountUser. Policy verifies membership on reads and write authority on writes, including the row's destination using WITH CHECK. Keep same account context through nested service calls; reject attempts to switch it. Freeze a consistent lock order covering the account membership lifecycle and mutating requests. The last-admin invariant needs an account-level lock across supported role changes; the feature mutation rechecks the actor’s membership inside its transaction. If revocation wins, requests fail. If a write already committed before revocation, preserve it; future requests fail. Validate connection reuse, rollback and worker paths with the real non-owner, non-superuser, non-BYPASSRLS database role. DB policy is defense in depth for ordinary data access, separate from credentials on the host. Do not let runtime switch into the migration role.

**Jobs:** A user task records actor and account on enqueue. Re-resolve them before user work. Only bounded maintenance steps such as orphan object cleanup use a narrowly scoped maintenance path with explicit allowed operations. Keep it away from request credentials and avoid a general capability to read other tenants. Newly added user-owned records never bypass the user-scoped write path.

## Data and retention

Use team-namespaced tables/models and migrations. B assigns exact names and constraints at freeze. Remove optional upstream branding enrichment from the pilot path if it needs unrelated egress or can overwrite owner input, or store/display the business name in the separate Plugent profile. Prove the selected behavior with a production-like scheduler while Hub access is blocked. Indexes below guide the first implementation.

| Entity | Fields and invariants | Access or index |
| --- | --- | --- |
| Native Account / AccountUser | Business and member identities, per-account role | Existing membership uniqueness; no duplicate tenant store |
| Business profile | `account_id`, template/version, wizard step, revision | One per Account; update with expected revision |
| Business settings | `account_id`, language, tone, delivery amount and instructions | One per Account; Owner only, separate update revision |
| Template definitions | Six versioned code/seed entries and typed field definitions | Stable key/version; no tenant data; preserve compatibility for existing items/previews |
| Catalogue item | `account_id`, id, kind, name, description, category, SKU, status, BDT price, stock, custom fields, revision | Account + ID/index and unique non-empty normalized SKU per account. Delete via archive in Phase 1 proposal; exclude archived from default lists. |
| Variant | `account_id`, item id, options, optional override on price/stock, revision | Composite account/item foreign key; unique normalized option signature within item. |
| Catalogue media | `account_id`, item id, object key, byte count, content type, lifecycle status | Composite account/item foreign key. Only attached records are readable. Object key generated on server. |
| Knowledge | `account_id`, question or title, body, entry type, active, revision | Index account/type/active. Private; active content feeds Phase 2 later. |
| CSV preview / result | `account_id`, initiator user, schema snapshot/version, parsed rows, counts/errors, digest/expiry, terminal confirmation result | Preview ID is submission identity. Account+user ownership, lock on confirm, no confirmed result mutation. TTL drops row data only after successful retry period. |

Represent BDT as PostgreSQL `numeric(12,2)` and decimal strings in JSON. Reject values with more than two decimal places before persistence rather than allowing database rounding. Proposed `price_mode=fixed|quote`; fixed amount required and nonnegative, quote has no amount. Proposed null stock means untracked, never zero by conversion. Stock is an integer ≥0 when tracked. Use UTC timestamps and display Asia/Dhaka. D/A confirm exact allowed locales and display with B/C. Template shape allows six sets of fields without six table designs. Freeze whether duplicate archived SKUs may be reused; proposed preserve uniqueness to avoid ambiguous history. Phase 1 delete/archive UX must clearly hide and remove the item from normal lists.

## API contract draft

Prefix `/api/v1/accounts/:account_id/plugent`. JSON envelope `data` for success, `error: { code, message, fields[] }` for errors and `meta.next_cursor` for lists. Body/query schemas have an explicit allowlist. Structured logs carry request ID and safe metadata, never the original CSV or private source content. Auth/session conventions remain the pinned CE dashboard API pattern.

| Method and suffix | Input → main output | Contract |
| --- | --- | --- |
| GET/PATCH `/setup` | Account profile + progress; step updates with `revision` → current wizard state | Server validates completed steps. Stale write 409 and client reloads before retry. Saving template never silently clears populated data. |
| GET `/templates` | → definitions, versions and field validation | Draft mocks must reflect the same versions as the backend. |
| GET/POST `/catalogue`; GET/PATCH/DELETE `/catalogue/:id` | Filters/cursor or validated item body → item, readiness, revision | 201 create, 200 read/update, 204 archive; 409 for stale revision/SKU conflict, 422 validation. Account is server-resolved. |
| POST/PATCH/DELETE nested variants | Valid option keys, BDT string, nullable stock, revision | Parent and child account linkage checked both by query and FK. |
| POST/GET/DELETE nested media | Restricted image upload, account item media ID → metadata, authenticated bytes, or revoked access | Upload 201 only after the private image is saved. The local candidate saves and removes image bytes with the catalogue transaction. |
| GET/POST/PATCH/DELETE `/knowledge` and item paths; GET/PATCH `/settings` | Versioned entry/settings, progress-safe fields → persisted record | Read/write against membership matrix, no logs of full knowledge bodies. |
| GET `/catalogue/import/template`; POST `/catalogue/import/preview`; POST `/catalogue/import/confirm` | Versioned UTF-8 BOM template; uploaded CSV → preview rows and errors; preview ID → persisted result | Preview returns count/errors and expiry. Confirm uses only stored normalized rows. 409 stale/conflicting preview, 410 for never-committed expired preview, 413 limit, 422 malformed/invalid. |

### Phase 2.3 owner review of seller notes

`POST /api/v1/accounts/:account_id/plugent/knowledge/suggestions` remains a read-and-classify action. It returns transient candidate rows. Owner review uses the existing knowledge create endpoint with the final editable entry fields and `review_decision`. The existing direct create and revision-checked `PATCH /knowledge/:id` still accept their original field shapes.

| Decision | Saved result |
| --- | --- |
| `publish` | Active and public. Eligible for replies in its scope while unexpired. |
| `private` | Inactive and private. Kept for the Owner. |
| `inactive` | Inactive. Existing server privacy screening still applies. |
| Discard in the review screen | No record is written. |

A reviewed request supplies one recognized decision and omits the `active` and `private_entry` overrides. Rails derives the flags, checks owner membership, validates expiry and product scope, and persists the entry. Create, update and list responses include the read-only `publication_status` field (`published`, `private`, `inactive`, or `expired`) and `assistant_eligible` boolean. A published entry with a hidden or archived linked product stays published but is ineligible until the product is visible. The owner API and assistant search use the same account-scoped eligibility rule. A search still needs to match the entry and its shop-wide, category, or linked-product scope.

Rails filters knowledge titles and source bodies from request logs and suppresses SQL debug output for the knowledge write. Request action, decision, outcome, and unrelated SQL remain available for diagnostics.

Drafts, original excerpts, and warning acknowledgements live in the review screen for this workflow. The saved entry retains its final content, scope, aliases, flags, expiry, stable ID and revision. The existing RLS rules and `search_shop_knowledge` contract continue to govern assistant reads.

## Walkthroughs and failure behavior

### Save and resume setup

Owner logs in and picks the business template. Vue sends the expected revision from the account-scoped setup record. Rails uses the policy checks and revision to update one step in a short transaction. On refresh, the progress derives from saved fields and accepted step metadata. After navigating to another account, Vue cancels or discards any late previous-account response. Cache/draft keys include account and user, and signed-out state is cleared. A second tab using an old revision receives 409 without replacing newer fields. CSV and image steps cannot falsely mark progress from an upload that never committed.

### Private product images

The local Phase 1 candidate uses a bounded PostgreSQL table for private images. An Owner can attach up to four JPEG, PNG or WebP files per item. The server checks the decoded size, rejects animation, strips metadata and stores only the re-encoded WebP, with a 5 MiB limit on input and stored bytes. Image rows and their parent share an enforced shop boundary. Upload and archive use the shop transaction, so archive can remove the image bytes with the item update. Authorized catalogue readers can load the image through the account and item endpoint. Anonymous and foreign-account requests cannot open it. The same PostgreSQL backup covers the catalogue and these images. Native inbox attachments still use their configured storage and need their own backup.

The object-storage design below remains the scaling option. Reviewed capacity limits, retention for backup copies and a staged restore are release decisions.

Owner submits a bounded multipart file to the Rails account endpoint. Reject unsupported sizes and formats (proposed JPEG/PNG/WebP; 5 MiB and a decoded pixel bound), validate actual bytes through the decoder, strip metadata on re-encode, and allocate a server-owned random key. Reserve pending metadata in PostgreSQL, write bytes outside the DB lock to the private store, then finalize by moving the pending marker to attached only while it still owns its upload claim and the parent item is active and authorised. Give the upload reservation a bounded lease. Cleanup waits for expiry plus the maximum upload deadline, claims the marker before purge, and never purges an attached object. Failed or late puts cannot finalize and keep a durable reconciliation marker so a possible late object is removed. Confirm absence before retiring the marker. Archived items reject reads and cannot race a late finalize. Recheck membership and item status before finalize. Failed delete/upload or interrupted finalize yields an unservable pending/orphan object for retry/cleanup. Reads go through the authenticated account/item/media endpoint with private/no-store caching. No public, generic Active Storage or reusable presigned URL for these objects. Vue must load bytes using the existing authenticated API client, then create a short-lived local object URL. Revoke it on account switch/logout/route cleanup and discard stale outstanding fetch responses. Disable download/media routes only for Plugent data; baseline Inbox attachments are a separate regression check. On delete/revoke, app reads deny immediately; purge bytes independently with retry and grace for backup concerns. For native account removal, use a shared, tested lifecycle adapter for both scheduled and Super Admin removal, persisting a deletion/reconciliation record with object keys before any soft-delete users or tenant row removal. Cleanup can finish after the Account row is gone and uses maintenance authority limited to recorded keys. If this adapter is out of the pilot, explicitly block both removal entry points for Accounts with Plugent data before any side effects. Verify empty disposable native account creation, Inbox and deletion with actual runtime credentials even in that case. Quarantine suspended accounts. Never purge an object still owned by a restored or active record; reconcile tombstones with the restore point. [Rails authenticated controller guidance](https://guides.rubyonrails.org/active_storage_overview.html#authenticated-controllers)

### Bangla CSV preview and confirm

1. Owner downloads template version for the selected business type. UTF-8 BOM, header order and format spec are explicit. For input handle UTF-8 with or without BOM, CRLF, quoted commas/newlines and safely normalize Bengali digits where the field permits it. Reject ambiguous amounts, duplicate normalized SKUs, missing names, invalid headers and out-of-range values. Use a real CSV parser and cap bytes/rows/fields. Proposed limit is 1 MiB and 500 rows. Protect spreadsheet exports/fixtures against formula interpretation.
2. Preview stages normalized valid rows and row/field/reason errors in an account+actor-bound immutable record. Preview does not write to catalogue. Proposal: the first otherwise valid occurrence of a normalized SKU in a CSV is eligible; later eligible occurrences are errors. Existing SKU is a conflict. Preview shows which rows will be imported. File changes are handled through a new preview.
3. Confirm requires explicit consent. Lock preview/result row, re-check actor/role, template compatibility and current conditions. A prior committed result for the same authorized actor is returned before expiration is checked. Otherwise require an unexpired preview and same template rules, then write all preview-valid rows in one short DB transaction with DB uniqueness and persisted confirmation result. No provider calls or jobs inside it. If another request created the same SKU, roll back all rows and return 409; prompt for fresh preview.
4. Retry the same preview ID after timeout or reload. A crash before commit writes nothing. A crash after commit still has the result to return. Prune staged payload after a configured retention interval without losing the terminal idempotency record during supported retries. Proposed retry window: seven days from commit, with payload trimmed when processing no longer needs it. Preserve a scoped tombstone for expired results through the published window or retention milestone. After result expiry return 410 for a known tombstone and 404 for an unknown or purged ID. Neither path may create rows. The body contains only preview ID and explicit confirmation; reject mutated import data. Export/import result logs contain counts and safe references.

### Phase 2.3 seller CSV column mapping

Use the existing account-scoped import resource. The exact-template path still posts only the file to the preview endpoint. For a seller CSV, an Owner can use **Map columns** to inspect the file and choose how it fills the saved template.

| Request | Input and result |
| --- | --- |
| POST /catalogue/import/headers | Multipart `file`. Returns `headers`, `fields`, `required_fields`, `template_key`, and `template_version`. Creates no preview or catalogue row. |
| POST /catalogue/import/preview | Multipart `file` and optional `mapping` JSON object keyed by destination, with exact header labels from inspection as values. Mapped `accepted` rows include `values`, the staged item data with normalized BDT, nullable stock, and typed template fields. The existing valid row count, row/field notes and expiry still apply. |
| GET /catalogue/import/preview/:id | Restores the same staged row review or the confirmed receipt for the initiating Owner. |
| POST /catalogue/import/confirm | JSON `{ "preview_id": "…", "confirmed": true }`. Catalogue writes use the staged rows. The receipt includes the created item IDs. |

Rails SQL debug logs redact the SKU conflict lookup and both staged payload binds, `rows` and `accepted`, while retaining the query and operational metadata, such as the preview ID and file digest.

For the **Other** template, a file beginning with `Product,Code,Mode,Amount,Units,Fabric` can map as `{"name":"Product","sku":"Code","price_mode":"Mode","price_bdt":"Amount","stock":"Units","material":"Fabric"}`. Required mappings are `name` and `price_mode`. Map `price_bdt` for rows with a fixed price. The remaining destinations are SKU, stock, and the fields of the selected template. Headers have surrounding whitespace trimmed and must be nonblank and unique after Unicode normalization and case folding. Each source column can be assigned once. The mapping path accepts up to 100 headings. Existing byte, row and field limits apply.

The source and its mapping are evaluated together for each new preview. Unmapped columns are ignored. The current create-only behavior is retained: the first otherwise-valid normalized SKU can be staged, later occurrences and existing SKUs receive row errors, and explicitly confirming commits the preview-valid subset together. The fixed-template path continues to reject a populated image reference. Image references are unavailable as mapping targets. A late SKU conflict rolls back the confirmation. Preview expiry is 30 minutes, and a confirmed ID replays its receipt for seven days.

## Capacity and operations

**Pilot assumptions to validate.** 20 businesses, 5 staff accounts per business, 2,000 catalogue imports/items per business over the pilot, 2 images/item at 500 KiB average. 100 active users × 60 actions/day ÷ 86,400 ≈ 0.07 average requests/s. Model a 20-user burst at one request every 2 seconds, about 10 req/s; size query checks at 20 req/s plus two simultaneous capped imports. 40,000 items × 2 KiB ≈ 80 MiB raw catalogue payload before variants/indexes. 80,000 images × 500 KiB ≈ 38 GiB object storage. Upload, download and copies/backups add bandwidth and storage. These are workload hypotheses, not measured capacity or commitments.

**Proposed service targets:** p95 <300 ms for ordinary paginated API reads and <5 seconds for 500-row preview/confirm under pilot concurrency, measured in staging; uploads measured separately. Restore objectives to prove for pilot: RPO ≤24 hours, RTO ≤4 hours across DB and media. Stage backup coordination with an agreed restore point or write pause. Observe Rails error/latency, DB wait/pool timeouts, Sidekiq delay/retries, storage errors, abandoned media and confirmation conflicts. Investigate if p95 sustained above target, jobs stop draining, or tenant checks fail. Start one app host and managed DB plus backups; note host/DB single points until redundancy is implemented. Vertical scale and bounded/indexed reads first. Use native Redis for queue and configurable limits. No shared tenant response cache initially; public static assets may cache, private endpoints no-store. Measured load precedes adding cache, workers or replicas.

**Deploy and recover:** Build pinned CE image with notices, migrate using separate migrator, rehearse compatible app rollback on staging with pending jobs and extra columns, and keep feature activation behind a release switch. Save DB backup and object recovery evidence; verify restored access patterns between two tenants. If rollback cannot read new durable writes, stop and recover forward or exercise a separately reviewed restore with a known data-loss window.

**Skill diagnostic: 8/10 (6 of 8 design rows).** Requirements/estimates, DB scaling, queues, monitoring and deployment are specified. Full redundancy and read caching are intentionally absent at pilot scale. Add failover/extra app replica when required uptime justifies it. Add an account-keyed cache with invalidation only if measured reads justify it. The score measures design coverage, not working code.

## Implementation seams to confirm in the repository audit

- B owns `db/migrate/` and model constraints plus scoped context/storage interfaces. Start from the existing `Account`, `AccountUser`, policy and worker hooks. Inspect the pinned migrations and schema rather than rewriting account data.
- C owns account-namespaced Rails routes, controllers, request specs, business services, data serializers and JSON contracts. D uses the existing Vue dashboard routes/API clients and app-level account store. Exact namespace and client conventions belong in P1-04.
- A uses the existing build/test conventions to prepare separate fixtures, release evidence and reproducible staging settings. E2E exercises B/C/D outputs under the same CE image.

## Source and decision checkpoints

- Pinned scope: [Chatwoot v4.20.3](https://github.com/chatwoot/chatwoot/releases/tag/v4.20.3). Verify exact pinned tag and runtime environment in P1-01/02.
- Native boundary: [account base](https://github.com/chatwoot/chatwoot/blob/v4.20.3/app/controllers/api/v1/accounts/base_controller.rb), [account helper](https://github.com/chatwoot/chatwoot/blob/v4.20.3/app/controllers/concerns/ensure_current_account_helper.rb), [account membership](https://github.com/chatwoot/chatwoot/blob/v4.20.3/app/models/account_user.rb).
- DB controls: [PostgreSQL 16 row security](https://www.postgresql.org/docs/16/ddl-rowsecurity.html). Platform feasibility, actual signup/reset, mail, storage, and role/app deploy changes require staging checks.
- [Execution and dependency order](01-foundation.md) · [Design review and acceptance matrix](11-phase-1-design-review.md) · [Source requirements and divergences](09-requirements-traceability.md).
