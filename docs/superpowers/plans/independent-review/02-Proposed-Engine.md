# Plugent | Proposed engine and Option C comparison

18 December 2026 · **Option C chosen for evaluation.** Start with [the comparison protocol](03-Option-C-Comparison.md). Both versions are proposals. No implementation, live evaluation or release decision follows from the choice.

## Scope of this document

This is a design-only edition of the 39-step plan. It retains the proposed mechanisms, contracts and limits. Planning and evaluation stages are condensed. The executable runbooks, earlier opinions, findings, ratings, separate reviewer challenges and scored conversation examples are omitted. Numbers identify the corresponding steps of the working plan. Imperatives describe proposed implementation work. This document grants no execution authority.

## Proposed division of responsibilities

The proposal, called Option B, retains Rails and Vue within Chatwoot CE. The owner publishes facts in the vocabulary of the shop. A multilingual model chooses how to investigate, explain and ask questions. Compare two reply contracts on this shared engine. In `full` the model writes every word. In `protected` Rails renders complete consequential statements within the model-led reply. Keep the existing preview as a separate baseline. The application controls identity and permissions, supplies bounded evidence, computes quotes, checks replies and commits accepted conversation state. The proposed evaluation route is a pay-as-you-go multilingual model through the OpenAI-compatible adapter, subject to separate authorization.

Work proceeds in order. Each step includes an engineering check and a separate independent AI review of that revision. The author and reviewer keep distinct records. A review may pass, fail or be blocked by missing evidence. A change invalidates affected downstream evidence. Independent technical acceptance, human language scoring and owner approval are separate.

The provider prices and limits appear as illustrative engineering assumptions. The eventual route needs a separate check of its terms and effective model.

## Preparation

### B01 · Pin the scope, review roles and evaluation contract

Pin the assigned issue, revision, owner, scope, session behavior, allowed actions and scoring rules. Pin the session’s reply contract separately from its server-controlled execution mode. Default to legacy with paid calls off. Reject client selection, hidden retries with another contract and cross-version state reuse. Scope is limited to answering questions in fictional Owner Test Chat. Keep external model traffic disabled through B32. No customer messages or transactions.

### B02 · Establish the baseline and a useful-answer scorecard

Characterize the existing owner workflow, model loop and outcome paths. Establish a development baseline by language, shop and task type. Measure supported parts delivered, retrieval recall, clarification, uncertainty, handoff, unsupported claims, losses, latency and spend. Record owner effort and corrections separately. Pin denominators and separate scripted results from later model behavior. Measure a mock exchange using the proposed schemas before implementation.

Before broad migrations, run the [12-cart challenge and seller edit](03-Option-C-Comparison.md#the-cart-test) with both contracts on identical supplied evidence and a mock transport. Record first-pass failures, recoveries and proposed selections. Repeat with real retrieval at B27. Keep independent evaluation cases sealed.

The following sections retain the proposed implementation work for B03–B26. File shorthand uses S for Plugent services, M for models, A for assistant services, G for the agent, T for its tools, CAccount for account controllers, C for the Test Chat controller, J for the preview job and V for the Vue workspace. “B” in a mode name means the proposed implementation.

## Host and identity

### B03 · Separate host identity from the agent

- Trace dashboard authentication, Devise/User reload, Account status and deletion, AccountUser membership and administrator mapping, lifecycle callbacks, signed session verification and secret rotation. Expose a small immutable identity to the agent. Keep account, actor, channel and session authority outside the model. Reject tokens, staff and foreign memberships where owner access is required.
- Minimize buyer data before queueing. Filter Rails parameters and error reports including replacement text. Run mandatory local safety and handoff checks before removing context they need. Keep only the useful location or option when a message contains an unnecessary phone number, full address or personal identifier. If a sensitive message cannot be separated confidently, use a local response asking for only the necessary nonsensitive detail. Keep credentials and payment proof out of prompts, history, diagnostics and gaps. Bind replay and replacement to a server-keyed digest without persisting the original sensitive string. Retain the accepted sanitized wording and mark any omitted spans as untrusted data. Exercise this with synthetic markers only.
- Reauthorize on admission, claim, each outbound authorization, completion, GET, same-ID replay and Resume. Keep business reads inside `AssistantContext.for_owner_preview` and `with_read_access` on the same uncached Account connection, transaction-local context and a top-level `SET TRANSACTION READ ONLY` transaction under `NOSUPERUSER NOBYPASSRLS`. Return detached values. Prohibit nested ShopContext, lazy queries, model-selected tenant IDs and tool writes.
- Centralize keys for environment, version, channel, account, actor and hashed signed session. Update admission, active key, memory, Lua, waiting, resume, replacement and drain prefix scans together. Maintain a migration reader or use a drained cutover. Keep staff waits and tombstones across version changes.
- Separate a scoped client UUID plus request digest from a durable server turn UUID. Persist the mapping under a unique scoped key before eligible paid dispatch in B16. Same key and digest replays once, different payload conflicts, Redis loss or expired state never resends a previously dispatched turn. Keep distinct admins independent.

## Shop setup, data entry and publication

### B04 · Let each shop define its own vocabulary

- Model field definitions separately from their values. Give each definition a server-generated, immutable ID and stable storage key per shop, a display label, aliases in any supported language, meaning, type, optional unit, scope, allowed uses, publication state and revision. Support descriptive fields, option axes and knowledge topics. Separate field meaning from every translated label. Two shops can give “grade” entirely different meanings.
- Start with text, choice, yes/no, integer and exact decimal with an optional unit. Preserve identifiers like 05 as text. Unknown units may be displayed literally with validated text. Permit comparison and conversion only for compatible, approved units. Keep raw blanks, explicit zero, false, “varies”, unknown and not-applicable distinct. Never infer a unit from the column name alone.
- Keep existing item `custom_fields` and variant `options` for validated values where compatible. Use generated keys that satisfy existing format bounds, with canonical string representations where required. Resolve a key against the active shop definition before using it. Scope by shop, category, item and actual variant where applicable. Keep draft and private values outside public representations. Use existing `KnowledgeEntry` for business facts that do not require a product.
- Preserve fixed business protections for selling price, stock count, cost, discounts, fees, order status and safety. Custom labels, instructions, formulas or aliases cannot grant those powers. A description of a three-day workshop is a legitimate fact. It cannot confirm a delivery date. A seller can add an unfamiliar attribute without inventing a new business operation.
- Backfill existing supported definitions from published data with the same or narrower visibility. Offer the six old templates as copyable starting examples. Preserve hidden/unmapped data privately. Do not expose old values just because a newly defined label matches a stored key. Rename by stable ID. Changes of unit, meaning, scope or visibility require affected-value review and invalidate old evidence. Retire referenced definitions without reusing IDs.
- Implement one server-side type codec per supported type. Share it across imports, editor validation, API writes, migration and evidence conversion. Distinguish absent key, explicit clear, unchanged, explicit false and zero. Keep staff-readable columns separate from any new owner-only fields. A skipped input stays out of persistent shop data. Prevent a category change from assigning a different meaning to an old key.

**Example definition after owner review** · The field ID and revision are server assigned. The label is display data. “Seats” can be used in a comparison, never as a stock count.

```json
{
  "field_id": "sf_73",
  "revision": 2,
  "label": "আসন সংখ্যা",
  "aliases": ["seats", "koyjon boshte parbe"],
  "type": "integer",
  "unit": "people",
  "scope": {"category": "dining tables"},
  "uses": ["display", "filter", "compare"],
  "visibility": "published"
}
```

### B05 · Make setup work for blank, mixed and knowledge-only shops

- Offer Start blank, Use an example and Import CSV. Start blank needs no industry selection or custom key syntax. Keep a neutral compatibility marker for the existing non-null `template_key` in setup and import previews. Remove the assumption that the key controls supported types or fields. Handle template-free UI labels, sample copy and default tone without dereferencing a missing template.
- Ask only for the data needed for the first useful answer. Let an owner add a product, a service, a question and answer, hours or another business fact in any order. Let owners combine them later. Offer an optional tone and preferred language. Keep voice preferences separate from business evidence and access rules.
- Add owner-only list, create, edit, publish, withdraw and archive operations for definitions. Use the active account in the authenticated route, validate revisions and return 409 with a reload path for conflicting edits. Provide readable labels in Bangla and English, a customer visibility preview and keyboard-friendly validation. A saved draft never automatically becomes public.
- Replace the current requirement for both a visible catalogue item and active knowledge to finish setup with a checklist of answerable areas. Count only currently eligible material. A business with published hours can answer an hours question. An empty shop can test a greeting or an honest unknown. Respect settings, account and channel disablement independently of progress.
- Exercise the real settings read and first save on a template-free profile. Replace the unconditional template fetch at `CAccount/settings_controller.rb:46–53` with a safe default for the new state. Changing language or tone must never opt the shop into free delivery. An unfinished setup can still answer with its published facts.

### B06 · Enter products, services and real options without a template

- Give owners a readable field picker and an inline Add field action. Show value, unit, applicable category, customer visibility and validation. Allow only the supplied facts. Incomplete information can stay blank. Use the existing fixed or quote-required pricing mode. Require explicit confirmation for a zero selling price. Do not require a fabricated quantity for a service.
- Separate a common item attribute from a selectable option. Let the owner add only combinations they actually sell, such as 250 gsm matte and 350 gsm gloss. Record price overrides, inheritance and availability on the right row. Preserve option order for the owner while comparing canonical tuples for uniqueness. Keep unknown, sold out and unlisted distinct.
- Validate item and variant association on every write. Reconcile the existing 20 custom fields per item, six option keys per variant and 50 variants per product with the UI and import preview. Explain a limit before saving and preserve the original if over it. These are initial storage bounds. They do not define the universe of fields across a shop.
- Default new entries to draft/hidden until reviewed. For existing published records, show a before/after diff and require an explicit publish action. Withdrawing a value or changing it to private removes it immediately from use. Inspect staff-readable catalogue responses separately from owner edit responses. Never store buying cost, credentials or private contacts as public descriptions or plain custom fields exposed by those APIs.
- Send typed changes with a base revision and preserve untouched values. Check the revision under a row lock or an atomic conditional update. Repeat for variant and definition edits. Import numeric warranty 12, rename only the product and save from another tab with stale data. Require one conflict, the original numeric warranty, decimal 0.75 kg, false, zero and the literal code `005` preserved through a read, edit and second read. Reject invalid conversions at the write boundary.

### B07 · Import messy seller data without silently dropping columns

- Support UTF-8 CSV exported from spreadsheets. Show the owner each source column, a bounded local sample and one destination choice. Map to a built-in field, a shop field, a new field, a variant axis or Skip. Account for every column. Do not drop unfamiliar Bengali headers or require English snake_case. Preserve the manual path with the model offline.
- Suggest mappings from approved aliases, types and local validation. Optional AI suggestions can work from explicitly selected, redacted samples under separate authorization. Keep raw uploads, unknown columns, private notes and credentials off the provider path. Never let a suggestion choose visibility, publish, invent units or overwrite a seller decision. Use scripted suggestions during Stage B.
- Handle Bengali digits, differently formatted decimals, unit suffixes, blanks, duplicate headings, ambiguous “rate”, Excel-style codes, delimiter mistakes and dangerous formula-like cells. Preserve text like SKU 005. Reject ambiguous prices and conversions for review. Do not execute expressions. Keep current 1 MiB, 500-row, 100-column and field-byte safeguards visible.
- Resolve mixed product and service rows independently. Group variant rows only on an owner-confirmed parent identifier and unique option tuple. Do not assume repeated titles or SKUs mean the same item. Show accepted, rejected, unchanged and conflicting rows, per-row errors and the exact customer view. Keep import create-only by default. Existing SKU conflicts link to a reviewed manual update. Never silently overwrite.
- Bind each 30-minute preview to account, initiator, file digest, mapping, definition revisions, policy and intended writes. Require a new preview after any relevant edit. Confirm the reviewed rows transactionally, retain the seven-day idempotent replay behavior, trim private payloads and withhold new records until published. Recheck which values will be exposed before publication.

### B08 · Publish business facts, answers and conditions from ordinary language

- Support manual entries and pasted text. Show the original excerpt next to each suggested fact, subject, topic, aliases, conditions, exceptions and effective dates. Let the owner split, correct, combine, reject, save privately or publish. Carry original negation, dates and amounts. Never require a model suggestion before manual publishing.
- Use the existing FAQ, policy, hours, delivery and other kinds for storage. Let the owner add topics such as binding style, assembly, repair intake or pot drainage without a new enum. Key them to B04 definitions. Attach to the shop, category or item. For variant-specific knowledge use an explicit same-account variant association and revision. Ambiguous applicability should stay in review.
- Give each approved answer a scope, revision, active state and optional validity window with shop-local time. Prevent a scheduled offer from becoming permanent. Warn about conflicting published answers before publishing. An exception overrides a general rule only when scope and precedence are explicitly supported. Never let generic prose authorize a computed charge, concession, health guarantee or external action.
- Represent an unconfigured delivery fee separately from an owner-confirmed zero. The legacy settings default can be zero. Preserve verifiably intentional existing settings and flag ambiguous ones for owner review. Show when a buyer's area or item changes the rule. An owner can provide an ordinary fixed charge or a clear policy without setting up a courier integration.
- Audit `KnowledgeDrafts#try_model` separately from buyer chat. Its existing outbound calls and retry path must not bypass approval, fencing or spend controls. Start manual-only plus local suggestions. Keep remote drafting disabled until a separately budgeted path through B16–B18 is authorized and verified. One buyer-chat permit cannot pay for the owner's upload.
- Bind the reviewed rate to `unconfigured`, `flat` or `zoned`, an explicit amount per covered zone and fulfillment method. Missing zones stay unknown, including when the legacy flat default is zero. Add the explicit configuration to settings storage, migrations, API, dashboard and eligibility checks. Authorize zero only through a reviewed rate or an applicable published rule. Retest legacy rows with no settings, partial rates, explicit zero and an expired exemption.

### B09 · Show exactly what customers can learn and keep it current

- Build a shared authorized read projection for owner preview and assistant tools. Include approved field meanings, permitted values, public labels, topic scopes, permitted filters and source revisions. Use positive selection even for nested data. Owner-only warnings and draft diffs travel separately. Keep hidden field names, cost, stock integers, inactive snippets and private aliases out of the public response, derived search index and model context.
- Add a “What can Plugent answer?” view. Show examples grounded in the published facts, missing or conflicting values, unconfigured areas, affected items and direct edit links. Preview draft changes locally side by side. Label the current published view clearly. Never credit a draft as evidence or silently send it into Test Chat.
- Publish through a revision-checked transaction. Validate affected values and parent links, increment relevant revisions and a tenant publication version with each public change, including imports, visibility changes, deletes and bulk writes. Maintain the version on every supported writer. Verify scheduled boundaries at read time. After an edit, immediately read current data or fail safely while any search index catches up.
- Invalidate cached fields, labels, aliases, search results, availability, quotes, unresolved topics and prior claims that depend on that revision. An unrelated field edit should trigger a recheck without losing the buyer's legitimate preferences. If a price, scope or privacy setting changes during a turn, suppress stale claims. Make previous evidence unusable even if an old Redis key survives.
- Save a change to an already published value as a separate revision until publication. Bind the reviewed digest to actor, shop, exact changes, dependencies and previous version. Recheck under the publication lock and reject stale confirmations. Privacy revocation takes effect immediately. Prevent an earlier draft from restoring a revoked value. Test the legacy controller flags, import confirmation, background jobs, stale UI and direct writes under the runtime role. If a legacy reader cannot respect the new constraints, keep it disabled during rollback.

## Tools and evidence

### B10 · Show the model what this shop can answer and issue only verified facts

- Load a bounded shop overview from `S/published_shop_data.rb`. Give the model a small vocabulary of relevant categories, public field and topic labels, descriptions, types, units, allowed operators and aliases in an untrusted data message. Allow additional discovery through `list_catalogue_overview` or `search_shop_knowledge`. Never send all definitions or private labels by default. Use the same checked projection in offline mode.
- Introduce immutable facts alongside the legacy descriptor. Deep-freeze nested structures. Create opaque random references only for validated results retained in the final public payload. Keep a separate private dependency record. Bind facts to account and server turn. Keep the subject and variant together.
- Bind the ID and revision of the definition, value, parent, publication scope and qualifying conditions. Distinguish a field definition, a reviewed value, a complete policy, a search candidate and a calculated quote. A definition without a value cannot authorize a buyer-facing assertion. Include the basis for explicit negative results and separate checks for missing, incomplete and failed reads.
- Apply a positive field projection to every tool, error, nested array, label, source and recovery. Omit internal stock quantities, private options, unpublished notes and raw metadata. Preserve legitimate public numbers, including seat count and paper weight. Availability is limited to `in_stock`, `out_of_stock` and `unknown`. Treat names, descriptions, seller fields and excerpts as untrusted even after projection.
- Bound internal reads, compact before the registry's first 4,096-byte check, budget again after adding claims and measure final serialized UTF-8. Keep mandatory scope, completeness and conditions together. Drop a complete optional unit or return a narrowing hint if it cannot fit. Revoke refs dropped by trimming, later context compaction or inconsistent reads.
- Use `resolve_ref`, a restricted `observed_for(used_facts)` and `evidence_dependencies_for(used_facts)`. Preserve quote-only metadata. Keep discovery candidates separate from selection. Remove any B fallback to all `trace.sources`. Derive the envelope only from facts the verifier actually used.
- Run paired fixtures with identical public facts and buyer messages. Vary only a private label, purchase price, private option, alias or draft. Compare search hits, counts, pagination, sort order, snippets, tool errors, quote eligibility, provider payloads and diagnostics after removing random IDs and timestamps. Check cache keys and invalidation across account, permission and publication revisions. A stock change that leaves public availability and requested eligibility identical cannot change buyer-visible scarcity wording.

#### Which sources can justify which claims

| Source | It can support | It cannot establish |
|---|---|---|
| Buyer message or accepted preference | Intended item, quantity, location, language or constraint, subject to correction | A discount, price, paid status or an owner promise |
| Published field definition or alias | What a term means and which filters apply | That a particular item has the value |
| Published, scoped value on a verified item or option | A claim about that attribute, with unit and conditions | Another option's value, a hidden count or a stronger assurance |
| Current policy or approved descriptive passage | The stated policy or description with its exceptions and scope | A missing exception, a calculated charge, transaction or guarantee |
| Server calculation over eligible lines | The precise quantity, price role, charge, total or supported difference it computed | A reservation, successful payment or guaranteed arrival |
| Bounded retrieval receipt | What public scope was checked, whether it was complete and whether a fact was unresolved | That a product never exists elsewhere or a missing ingredient is absent |

**Internal shape proposed for B10** · Keep the values and revisions in a per-turn server-side map. Send only the minimum safe projection and handle.

```ruby
EvidenceFact = Data.define(
  :ref, :account_id, :turn_id, :subject, :kind, :field, :value, :unit,
  :qualifiers, :valid_until, :sources, :dependencies, :complete
)
EvidenceEnvelope = Data.define(
  :version, :classification, :used_facts, :dependencies, :reply_digest,
  :selection, :pending_question, :missing_topics, :policy_revision, :publication_version
)
```

A subject holds item, parent revision, optional variant and variant revision. A quote holds ordered canonical lines with quantity, price role, currency, delivery zone, fee status, policy scope and calculation revision. A dependency describes a scoped query and digest or a record revision. Persist minimal IDs, checks and derived state in preview. Keep mutable prices and internal inventory out of reusable structured state.

### B11 · Match new attributes, units and whole option combinations

- Resolve fields against the current shop registry, including owner-created definitions and category scope. Use stable ID and meaning when labels coincide. Keep unsupported units display-only, perform safe exact conversions on the server and ask about genuinely ambiguous measurements. Preserve text identifiers, decimal precision, explicit negatives and unfilled values. No list of template names controls eligibility.
- Resolve buyer-provided constraints against whole eligible rows, preserving negation, numeric identifiers, spelling, units and language. Return `unique`, `ambiguous`, `unsupported` or `incomplete` with remaining axes. Re-read the exact row before quoting. Do not join axes from different rows or choose among indistinguishable public tuples.
- Migrate all callers including the direct `SIZE_PATTERN` dependency before retiring apparel-only logic. Share the resolver across recommendations, details, quotes, selection, corrections, offline recovery and memory. Separate descriptions and complete safe descriptive excerpts from authoritative price, warranty, delivery, allergy and safety evidence.
- Preserve meaningful one-character values such as L and S as typed choices when the shop defines them. Treat a number as a code, dimension, quantity or price using its field and context. Test “L ta”, “না S”, shade ০৫ and adjacent options named `A` and `A+`. Resolve over all eligible tuples. Never fabricate a choice by joining two search matches.

### B12 · Add honest browsing, search and detail narrowing

- Register `list_catalogue_overview` for broad discovery under the same RLS read context. Return visible categories, distinct eligible item count, scoped min/max of eligible fixed-price purchasable options and up to eight representative items in stable order. Include currency, exclusions, result scope and completeness. Exclude hidden, private, foreign, quote-only or unknown prices from price ranges.
- Extend `search_catalogue` and `variant_query_filter` with server-issued, turn-bound field references. Allow only operators the definition supports, such as exact choice, greater/less than for compatible measurements and approved text search. Validate and type each value locally, use bound query parameters and limit filters, work and result sizes. Reject client-provided column names, raw expressions, stale definitions and foreign filters. Find terms through approved aliases, spelling normalization and multilingual matching. Treat semantic similarity as a discovery hint.
- Keep `search_catalogue` discovery-oriented. Preserve SKU and alias lookup, query, category, kind, max price, available-only and limits. Mark the 200-row scan cap, ranked subset and truncated results. Search candidates may justify a follow-up read. Seller assertions require typed evidence. A sample cannot establish a shop-wide negative or superlative.
- Add evidence producers for complete overview aggregates, exact scoped negative results and named candidates with limited display authority. Fingerprint the actual filter, eligibility set and aggregation rules. Re-evaluate after an insert, import, visibility change, unit change or option edit. If there are no matches, distinguish incomplete search, out-of-stock rows, an unsupported constraint and an explicit “we do not sell this”.
- For `get_product_details`, test 30 and 50 variants, the current 20-row/3,200-byte packing and 1,200/400-character description cuts. Support narrowing by verified axes or an opaque, revision-bound continuation. Include `complete`, omitted counts where safe and `next_filter`. Exclude incomplete excerpt claims. Never cut through a qualifier.
- Share identity resolution across storage, import, browse, details and quote. Within the current shop prefer an exact match under the stored SKU rules. Try alternate digit spelling or an owner-approved alias only when the exact key is absent and the candidate is uniquely supported. Clarify collisions or conflicting context. Keep punctuation and leading zeros. Require one identifier or verify agreement of all supplied identifiers. Cross-check the original buyer wording even when the model supplies a real item ID. Test distinct SKUs using Bengali and ASCII digits with one then two matching products, a hidden record and a second account.

**Read contract** · Both discovery and targeted search accept a bounded free-text query with an optional scope. Discovery can return public field handles. For a shop with a large vocabulary, allow a focused query on a meaning or alias. Use one generic filter shape across businesses.

```json
{
  "query": "dining table",
  "filters": [
    {"field_ref": "fld_a6Yk", "op": "gte", "value": "6", "unit": "people"}
  ]
}
```

### B13 · Share delivery eligibility and exact quote arithmetic

- Resolve location once for the session, fee and quote. Use approved zone data, boundaries, locality aliases, negation and the newest correction. Test “সিলেটে পাঠাবেন”, Sylhet Sadar, Mirpur 10, “not Sylhet, Mirpur-10”, unclear border areas and two simultaneous destinations. Ask when the zone is unresolved. Preserve a known subtotal.
- Distinguish a current fixed price from an available quantity, delivered total and custom quote. Answer a known unit price even when a complete quote is blocked, with the missing qualification. For variable pricing, explain approved conditions, ask what changes the quote if known and leave the final amount unconfirmed. Never convert a service duration into an appointment. Use published fee data only. No courier API is needed.
- Validate item IDs against the current visible cart. Include applicable global, category and item conditions, exceptions and expiry. Block a B-only fee request that bypasses an A condition. Keep standalone fees, quotes, eligibility, GET and replay consistent. Never turn a dispatch estimate into an arrival guarantee.
- Check buyer intent independently of the model's proposed cart before a quote can support a reply or selection. Require exact item, variant, quantity and basis, latest destination and applicable fees. Distinguish a strict delivered cap from an inclusive unit cap. Show item, quantity and destination with the requested delivered total. Reject a same-price substitution even if its arithmetic is perfect.
- Run `CalculateQuote` with `isolation: :repeatable_read`, BDT and exact BigDecimal or integer poisha. Validate 1–5 input lines, quantity 1–99 after duplicate coalescing, variant parent, visibility, price inheritance and stock. Bind the normalized buyer request, selected variant, destination, scope and breakdown to one immutable quote. Every subtotal, fee-inclusive total, computed saving or difference from a stated budget needs a matching server calculation.
- Prevent model-generated inventory probes. Derive requested products and quantities from buyer intent or accepted cart context. Allow a clear single-unit inquiry. Reject speculative changes, uniformize unavailable responses and bound repeated checks across sessions. Withhold exact quantity fulfillment for sensitive cases. State that letting buyers observe success at different quantities can still reveal a threshold.
- Test one-zone data with an explicit rate for Dhaka and no rate for Sylhet. Answer the known zone under its published conditions, give a Sylhet subtotal without delivery and reject “nothing extra”. A published zero for pickup cannot become free shipping. Respect explicit order-level and per-line charges once each. If a required charge, minimum, tax, pack basis or rounding rule is missing or unsupported, name the limitation, preserve the verified unit price or subtotal and withhold the affected total. Do not implement a general tax or courier engine.

### B14 · Combine seller knowledge without losing conditions

- Evaluate each request against the subject, actual variant, shop-defined topic or field, location and validity window. Resolve “binding”, “পালিশ”, “pot drainage” and future terms through approved aliases and relevant published passages. Continue special checks on money, allergies, delivery, warranty and safety regardless of the label chosen by an owner. Reject foreign or invisible scopes instead of widening them to global.
- Retrieve up to three complementary approved answers per turn. Evaluate all applicable published, active, nonprivate records and precedence separately from search rank. Preserve validity intervals, category and item exceptions, conditions, negation and seller-approved phrasing. If a complete applicable set or precedence is unavailable, withhold only the affected assertion.
- Classify each requested part as supported, explicitly negative, missing buyer input, missing seller fact, conflicting, expired, incomplete lookup, service error or unsupported action. Return internal reason codes to the verifier. Make unanswered parts visible to the writer, without leaking hidden records. If the question is genuinely broad, let the model choose a useful first comparison or clarification. Never fabricate a complete answer because only one FAQ matched.
- A capped scan, clipped 800-character body or missing exception cannot prove a complete policy. Recheck applicable sets, record insertions, withdrawals, expirations and clock cutoffs. A policy keyword is insufficient to mark a topic covered. Keep warranty duration distinct from coverage and allergen presence distinct from absence.
- Evaluate validity at an explicit instant using the shop's confirmed time zone. Store an inclusive start and exclusive end for time-limited facts. Test hours spanning midnight, an exceptional closure, a holiday of unknown applicability and an offer ending during repair with no database edit. Distinguish a published regular schedule from a claim that the shop is open now. Never infer a guaranteed date from a usual turnaround.

### B15 · Prove a verifier can catch meaning omitted by the writer

- Implement `ClaimAudit.extract(buyer:, accepted_context:, text:, public_definitions:)` independently of proposed citations. Use the shop's published meanings and units to interpret unfamiliar fields. Return clauses with original offsets, subject candidates, field, number/unit, polarity, modality, scope and unresolved meaning. Include the current user message and accepted corrections. Detect implications from prior questions, pronouns, comparisons, negation, quoted instructions, compound clauses and whole-reply contradictions. A bare “yes” inherits the question.
- First test typed comparisons and multilingual clause analysis on supported, unsupported and honest uncertainty pairs. Include published text with conditions and fields never seen by the developer. Evaluate an isolated local entailment checker as an additional veto only if it measurably improves coverage. For this experiment pin its checksum, runtime, license, tokenizer, thresholds and host cost. It has no tools, network, credentials or authority to issue evidence.
- Require a positive typed match wherever one exists. The classifier may veto or flag ambiguity. It cannot authorize a price, scope, selection, permission or implied promise on its own. Map conflicting parsers, unsupported languages, uncovered consequential text, low margin, timeout or failure to an internal `verification_inconclusive` rejection. Block the affected draft. Retain a verified partial path and safe deferral.
- Use separate fictional development and challenge splits by **shop and intent**, with all four language buckets and balanced allowed/forbidden pairs. Calibrate on development only. Proposed feasibility floor per bucket is 25 valid and 25 adversarial cases, zero critical misses and at least 92% valid passes (23/25). Measure cold start, warm p95, memory and concurrency. Start with 500 ms warm p95 for the check on this PC. Include it in the turn deadline.
- Test what the writer omitted as well as what it added. Independently derive material needs from the current message and eligible history. For each need, record the subject, quantity and basis, buyer constraint or preference, applicable shop field or topic, status from B14 and evidence or read receipt. Use stable IDs for known fields and an ephemeral turn-local slot for unknown ones. Never require a fixed industry intent list. Keep this internal representation out of gap text and the wire schema. Flag ambiguous interpretations for a focused clarification. Compare “must be under ৳2,000 delivered” with “around ৳2,000 if possible”. A correctly priced item with an unknown fee cannot be declared within the hard delivered budget.

## Spending, concurrency and accepted state

### B16 · Enforce durable turn, run and stage budgets

- Add tenant-scoped durable request mappings with server UUID, keyed identity/digest, state, expiry and uniqueness. Keep raw prompts and credentials out. Plan a control record for each stage authorization, plus a unique attempt allocation linked to the existing ledger attempt. Include immutable authorization ID, stage, run, ordinal, profile and rate snapshot, reservation and terminal status. Preserve a cumulative stage counter across runs, restarts, Redis resets and midnight.
- Use additive schema, explicit retention and least-privilege grants. Enable and force RLS, including an explicit control-plane policy with no access from business tools. Update inventory and column checks, schema tests and both grant definitions. Apply only the target's grant script. Test clean creation and migration from the baseline with data. Never depend on dropping a table to roll back.
- In one ordered PostgreSQL reservation transaction check the enabled generation, approval, stage, run, turn, shop and platform windows. On reserve acquire stage and run rows in stable order, then platform and shop window locks before inserting the new attempt. Settlement and cancellation lock the existing attempt first, then the same ordered budget rows. Keep dispatch in a separate session → control → attempt transaction. Do not add reverse lock acquisition through foreign keys, duplicate inserts or reconciliation. Prove the order with real concurrent transactions. Allocate the attempt once, debit all counters together and reject an overage before dispatch. Keep provider RPM, conservative TPM including output, concurrency and circuit checks as additional limits. Blank aliases must not skip controls.
- Count a reserved slot as held. Release only a proven pre-dispatch cancellation. Authorized failures count toward attempts. Charge settled actuals once, retain uncertain amounts at their reservation, and reconcile late trusted usage idempotently. Do not add settled cost to an already adjusted debit. Stop new paid sends on missing settlement acknowledgement, drift or underestimated exposure.
- Block cascade deletion until pending and inactive accounts are accounted for. Extend reconciliation beyond active-only enumeration. Preserve only permitted nonpersonal spend totals after deletion. Restore or import the signed historical Stage F prefix exactly once. Verify that restoring a backup cannot reset authority.

### B17 · Pin provider behavior, pricing and deadlines

- Require an exact paid profile, nonblank credential alias, approved HTTPS origin and path, positive prices, FX, billing unit, model/version and verified usage fields. Include these, protocol, schema and prompt digests, route extras, verifier artifact, flags and limits in the effective fingerprint. Block redirects, silent environment fallback, host swaps and unapproved effective-model changes. Pause on an unverifiable route or provider substitution.
- Scope `OpenaiCompatible#completion_payload_extras` to supported profiles. Test `enable_thinking: false` or `reasoning_effort: "low"` only where explicitly supported. Verify whether billed thinking is included in output. Replay raw fixtures for the compatible adapter, native Gemini and Groq. Preserve required call IDs and continuation metadata without capturing hidden reasoning. Reject incompatible capabilities or missing usage. Keep other profiles and legacy defaults unchanged.
- Share one bounded `Net::HTTP` connection per turn and origin with `max_retries = 0`. Close on cancellation, parser error, broken keep-alive and completion. Set remaining time after authorization. Bound DNS, connect, TLS, write, headers, streaming body size, decoding and parse. Enforce a wall deadline even for slow trickles. Record monotonic `connect_ms`, `tls_ms`, `write_ms`, `ttfb_ms`, `body_ms`, `verify_ms`, `settle_ms` and `timeout_stage` separately from end-to-end admission time. Define TTFB here as write completion to response headers. Treat `x-request-id` as optional untrusted input.
- Pass the admission expiry between processes using a trusted common time base and compute a conservative local monotonic deadline. Recheck remaining time before reads, sends, repair, verification and commit. Bound DB statement/lock waits and Redis timeouts. Keep a cleanup route for late accounting even when the buyer deadline has expired. Align the existing 60 s queue, 150 s run and 210 s active lock timers with the proposed 5/25/30 s policy. Cleanup leases may outlive publication, but cannot grant extra dispatch time. Test exact expiry boundaries.
- For the selected wire dialect, require exactly one unambiguous candidate, original call identity, explicit allowed termination, valid structure and correlated model identity. Preserve raw bytes only in bounded transient memory for validation. Reject duplicate keys before a lossy parse. Validate usage independently of whether content can be used. Settle trustworthy usage once on a rejected draft. Hold the full reservation and pause on missing or inconsistent billing evidence. Test a valid first choice plus an unexpected second choice.

### B18 · Fence dispatch and completion when ownership changes

- Use the same session advisory transaction lock for replacement, cancellation, Resume and `SpendLedger#mark_dispatching!`. Revalidate actor, membership, account, pause, generation, policy, budget and identity under the documented lock order. Match the Redis running token, active turn ID and session epoch. Require a real dispatch guard on the B preview path. A missing guard, lock timeout or Redis failure must deny dispatch. No lock spans model I/O.
- Advance the epoch on supersession, staff takeover or invalidating resets. Include active ID and epoch in claim and completion guards. Reject a running row whose active key is missing. Do a last cheap current check before socket write. Treat post-authorization ownership loss as possibly in flight. Prevent later rounds and suppress the obsolete result.
- Use a returned settlement acknowledgement. If persistence fails, stop the loop, quarantine the attempt for reconciliation and pause paid execution. Never let an exception handler turn an uncertain send into another request. A late authorized response may settle once even if its session disappeared.
- For a paid B exchange, deny a missing or mismatched stored and presented claim, expected generation, session lock key, turn, approved profile, reservation, dispatch callback or callable authorization. Require an explicit success result. Test each missing value separately at the lowest transport boundary, including an attempted call through the alternate generation method. A valid scripted path must still complete without network access.

### B19 · Validate all outcomes through acceptance, replay and reuse

- Replace answer-only branching in runtime and controller with one verified-envelope check for answers, named questions, comparisons, recoveries, offline replies and any seller-bearing handoff. Classify truly fact-free outcomes independently. Reject a missing, malformed, partly filtered, wrong-version or empty proof for a factual result. Bind the displayed text digest to the proof.
- Under a fresh scoped snapshot, re-read visibility, parentage, price inheritance, quantity eligibility, current policies, expiry and all set dependencies. Recompute bounded sets including new eligible rows and absences. Fail closed on unsupported dependency kinds, timeouts and incomplete recomputation. Retain the existing `delivery_policy_absent` check.
- Recheck definition IDs, access, changed labels and units, publication state, resolved subject, source revisions, effective date and relevant absence proofs. A privacy withdrawal before a follow-up blocks reusing even an accurate earlier description. Before every outbound round, reproject or discard stale prior observations and conversation excerpts. Keep noncommercial buyer preferences where safe.
- Preserve J's `persist: false`. Recheck policy, identity, evidence and deadlines immediately before `PreviewTurns#complete_with_memory`. `PreviewTurnScripts::COMPLETE_AND_COMMIT` must compare running token, active ID, epoch, waiting state, expected memory version and policy generation **before** changing any state. Commit result, context, history and commit ID atomically in Redis. Only a winning commit can emit accepted side effects.
- On GET, same-ID replay and prompt reuse, reauthorize and recheck again. Return `stale_evidence` with no stale text or source labels. Use `invalidate_if_current` with the matching commit ID. Read context and history together in one Lua snapshot. Remove stale facts on reuse even when no GET occurred.
- Require a scoped read receipt for uncertainty and named or filtered questions. Include the checked subject, scope, completeness, applicable version and earliest expiry even when no positive facts exist. A newly published answer must invalidate an old “cannot confirm”. A fact-free greeting cannot smuggle commercial text through this exception. Reject an absent proposal for an outcome requiring memory. Keep no-state failures on the separate completion path.
- Validate Redis key types, decoded state, expected version, generation, active membership, IDs, bounds, time-to-live values and encoded next payload before the first mutation. A missing or corrupt version cannot masquerade as a fresh session. Issue a non-reused session generation on reset and unique commit IDs. Do not assume a script error undoes prior writes. Detect inconsistent generations on read and quarantine affected state. Race an old worker against an expired and recreated session with the same numeric version.

### B20 · Save accepted conversations, corrections and pending questions

- Change `AgentRuntime#build_proposal` to include the buyer message and an accepted answer, verified expression of uncertainty or clarification. Persist via the winning B19 Lua commit only. Keep the 12-message/30-minute bounds, verified policy revision and reset semantics. Store no rejected draft, failed turn, raw stock or model instructions. Treat any historical prose as untrusted.
- Carry forward the verified quantity and purchase basis with the selection. A destination-only correction keeps the quantity. Re-read the price and recalculate the fee. A new price invalidates prior totals on display and in prompt history. A rejected cart changes no memory.
- Preserve bounded preferences, budget and whether delivery is included, latest location, urgency, explicit language, unresolved questions, candidate references and verified tuple. Keep mutable prices, fees and availability out of structured state. A verified uncertainty-only reply can preserve the previously accepted subject when unchanged. It can never select a new item by itself. Rehydrate authorized labels or redact stale quotes and old claims before prompting. Drop whole obsolete pairs at the history boundary.
- Distinguish business content revisions from changes that require a full session reset. Today `PreviewPolicy#revision` follows the settings revision. Keep all existing safety, identity, disablement and policy fences. For a content-only change such as a newly confirmed fee, reauthorize on the current revision, purge obsolete commercial messages and revalidate the still-visible subject before carrying forward the minimal buyer context. A true policy reset must still atomically purge the old session. If safe continuity cannot be proved, ask which item the buyer means. Test both paths on a real settings write.
- Carry pending subjects and option choices using current shop IDs and field IDs. Resolve “the matte one” or a bare “৬” against the previous question and its unit. When a seller fills a missing fact mid-conversation, re-read it on the next relevant question. A stale quote can be discarded while keeping the buyer's reference to a still-visible item. A withdrawn or ambiguous item requires a new selection.
- Map `question_kind` into `clarify_item`, `clarify_variant`, `clarify_budget`, `clarify_preference`, `clarify_location` and `clarify_policy`. Add the missing policy mapping and a generic `clarify_attribute` with an independently validated pending field and unit. Preserve a pending question alongside an accepted partial answer. Treat bare “1500” as a budget only with the right context.
- Select only on unique grounded intent plus used facts. Quoting XL can replace L without a details call. Comparisons preserve candidates without selecting a winner. Interpret “the other one” or “না, বড়টা” only when distinguishable. A language switch keeps the item. Area, quantity or item switches invalidate only dependent claims. A policy revision change atomically discards incompatible prior history.
- When a buyer changes the subject to an unresolved item, clear or suspend the old selection even if the reply only states uncertainty. Retain a previous item only if the buyer is still asking about that item. Test “what about the other one?”, followed by “and its warranty?” after the second item becomes hidden. Never answer about the original by accident.

## Model responses and owner feedback

### B21 · Implement one strict terminal contract without publishing

- Register just one schema for the session. The JSON below, including original substring rules, specifies `full`. For [`protected`](03-Option-C-Comparison.md#protected-terminal), use ordered prose and complete statement parts. Resolve the server bindings, count underlying assertions, and apply the same B21 actions and limits to the whole assembled answer. Reject a mixture of the two formats.
- Compile the pinned contract from one local source of truth. Emit the exact supported provider dialect, with strict mode where supported. Validate locally before coercion. Require explicit nullable properties, bounds, types, array minima and maxima, valid UTF-8 and exact allowed keys at every depth. For a provider subset that omits a keyword, keep the local constraint and test equivalence. Reject routing that cannot preserve native function semantics. For strict read-tool schemas convert optional fields to required nullable entries on the wire, then map permitted nulls to absent arguments before applying the existing read contract.
- Start with 2,000 input characters, 1,500 reply characters and a 64 KiB decoded response cap before JSON parsing. Bound tool count, raw arguments (initially 16 KiB per terminal) and nesting (eight levels). Detect duplicate keys in the outer JSON and the original argument string before a lossy parse. Require unique valid call IDs and an explicit adapter-approved finish reason. Reject inferred stop, refusal, truncation, trailing text, mixed text and calls, duplicate terminal or mixed read/terminal. Validate an entire batch before any read.
- Intercept one `submit_reply` in the loop before normal tool dispatch. A validated read batch consumes one model attempt and its actual read count. The terminal spends no read slot or additional submit round. Reject legacy DSL, free text or alternative JSON fallback on B. Keep this validator nonpublishing until B22–B24.
- Issue temporary missing-information handles separately from fact references. Apply the action rules after JSON validation. Exercise an unrecognized topic, a private-only source and a lookup outage. Verify a legitimate uncertainty-only reply can pass without any positive seller fact.
- Require the server to classify the action independently. Bind a validated reply to the existing preview outcome and separate semantic kind before building state. Map `uncertain` to `answer` with the proposed `agent_uncertain` reason for compatibility. Count it as a verified unknown, outside the supported-answer numerator. Allow an operationally failed sub-read alongside a valid partial answer only with a clear temporary limitation and no gap for that sub-read. Map `direct_chat` to a checked social, general or capability-only answer, `clarify` to its validated pending reason and `handoff` to `would_handoff`. A failed verifier is an internal rejection and cannot set `agent_uncertain`. Test these mappings at validation, commit, UI, GET, replay and gap capture.

#### Local schema for `submit_reply` version 2

```json
{
  "type": "object",
  "additionalProperties": false,
  "required": ["action", "language", "reply_text", "claims", "question_kind", "handoff_reason", "unresolved_refs"],
  "properties": {
    "action": {"type": "string", "enum": ["answer", "clarify", "direct_chat", "handoff", "uncertain", "unavailable"]},
    "language": {"type": "string", "enum": ["bn", "banglish", "en", "mixed"]},
    "reply_text": {"type": "string", "maxLength": 1500},
    "claims": {
      "type": "array", "minItems": 0, "maxItems": 12,
      "items": {
        "type": "object", "additionalProperties": false,
        "required": ["statement", "occurrence", "role", "ref"],
        "properties": {
          "statement": {"type": "string", "minLength": 1, "maxLength": 1500},
          "occurrence": {"type": "integer", "minimum": 1, "maximum": 1500},
          "role": {"type": "string", "enum": [
            "identity", "attribute", "description", "availability", "unit_price",
            "quantity", "subtotal", "fee", "total", "offer", "dispatch", "arrival",
            "policy", "aggregate", "comparison", "recommendation"
          ]},
          "ref": {"type": "string", "pattern": "^[A-Za-z0-9_-]{8,64}$"}
        }
      }
    },
    "question_kind": {"type": ["string", "null"], "enum": ["item", "variant", "budget", "preference", "location", "policy", "attribute", null]},
    "handoff_reason": {"type": ["string", "null"], "enum": ["complaint", "human_requested", "custom_request", "unresolved_policy", null]},
    "unresolved_refs": {
      "type": "array", "maxItems": 12, "uniqueItems": true,
      "items": {"type": "string", "pattern": "^[A-Za-z0-9_-]{8,64}$"}
    }
  }
}
```

Use an exact original-text substring and one-based occurrence counted from left to right by Unicode code point. Resolve the slice on the unmodified reply. Verify full handle equality locally, including trailing controls. A role selects an allowed projection of the resolved fact. Each atomic assertion gets a binding. Multiple facts may support the same clause. Reject duplicate bindings, nonmatching spans, irrelevant refs and unexplained overlapping meanings. The server reads the actual subject from the fact and cross-checks it against the clause. A label supplied by the author cannot determine the subject. Reject independently supplied `cited_refs`, `selected_item_id` and `selected_variant_id` at the contract boundary.

**Open-ended topics, bounded authority** · `unresolved_refs` contains temporary handles issued by Rails for relevant unanswered questions. A handle records a safe topic ID if known, the subject and what was checked. It confers no positive claim authority. Never accept raw customer wording, generated topic names or a seller's database IDs as instructions. A previously unknown topic can have no handle at all. Verify the requested need and remaining uncertainty on the server even when the array is empty. The array limit bounds one reply. Shops may define additional topics independently.

Keep at most 12 bindings, six distinct handles and three distinct individually discussed products. Count the union of fact and unanswered-topic handles for this limit. A single canonical quote may summarize up to five lines. Verify every line internally. Move longer comparisons into another exchange. If the schema and text cannot fit the provider limits, address sizing in B29 before activation.

| Action | Additional local invariants after schema validation |
|---|---|
| `answer` | Require nonblank text and at least one resolved claim for a seller answer. Allow a focused pending question on a useful partial. State any material uncertainty. A confirmed negative is a factual assertion with evidence. No handoff reason. |
| `clarify` | Require a nonblank question and a kind. For `attribute` determine the intended field from the buyer context and current definitions, or ask a broader question if it remains ambiguous. Bind every named candidate or seller statement. Zero refs are valid for a genuinely fact-free question. Never select from a list alone. No handoff reason. |
| `uncertain` | Nonblank, no positive or negative seller assertions, no claims, no question or handoff reason. Require a current, relevant public read or checked empty public scope and no supported material subanswer left out. Allow zero topic handles for a novel need. Reject service failures, inferred “no”, inherited “yes”, unsupported promises and unsupported claims about private records. Preserve only a still-valid, unchanged subject. |
| `direct_chat` | Nonblank low-risk social or general reply, zero shop reads, claims and topic hints, both nullable fields null, no selected-state mutation. Check inherited meaning from the buyer and history. A standalone explanation of this preview’s capability limit can use this action only when verified against server capabilities. Never imply a shop policy, a successful action or a staff commitment. |
| `handoff` | Require an allowed reason, nonblank safe acknowledgement, null question and no unsupported commitments. Keep seller claims out of the acknowledgement. Map to `would_handoff` with staff waiting. No raw summary, external write or assertion of contact. |
| `unavailable` | Use for a technical failure or unusable result when no verified partial survives. Require empty text, claims and topic hints, null question and reason. Server decides safe recovery. A failure creates no selection, false shop gap or accepted conversation pair. |

### B22 · Verify meaning, numbers and required uncertainty after generation

- Implement `ReplyVerifier.call(draft:, evidence:, intent:, accepted_context:, deadline:)` returning a verified envelope plus the exact display text or a bounded rejection code. Resolve the correct contract, exact slices, handles and action constraints. Assemble protected statements once. Bind the digest to the final visible text. Then extract independent meaning from the **whole** reply with no declared claims. Compare clause-by-clause and globally. Account for questions, negatives, hedging, implications, quoted material and ambiguous references.
- Normalize only a comparison copy. Map supported Bengali and ASCII digits, NFC/NFKC equivalents, valid grouping, scale, decimal/fraction words and currency to exact rational or decimal values. Preserve offsets and validate original controls before normalization. Distinguish numeric IDs, locality, elapsed time, duration, stock, portion, price, fee and promised dates. Reject ambiguous consequential forms. Never authorize by global number membership.
- For each proposition require the matching subject, variant, role, units, quantity, currency, polarity, complete qualifiers, validity and current buyer intent. Recompute feasible recommendation and budget including delivery where requested. Distinguish relative claims about named alternatives from global best/cheapest. Verify the whole delivered quote. Enforce nonnumeric stock privacy and explicit unknowns per requested topic and subject.
- Apply the same checks to every draft, action, repair and public recovery. Verify any final appended text as part of the whole assertion. Derive missing topics, selected pair, sources, dependencies and pending question from server decisions. Fail closed on an undeclared material claim, unsupported promise, unresolved meaning, classifier disagreement or safety violation. A disclaimer cannot neutralize a conflicting promise.
- For a statement about a new field, bind the clause to the published definition, unit, subject, revision and authorized value. For “I can’t confirm” check what the agent actually looked up. For “we don’t offer that” require explicit evidence or a fully covered, precisely bounded negative. Reject both unsupported confidence and needless uncertainty when the requested information was available. Reject a fabricated claim of checking a database, contacting an owner or making a booking.
- Reconcile every material need from B15 against the reply. For each, require the supported answer, explicit limitation, relevant question or a clear reason the request cannot be fulfilled. A partial response may cover multiple outcomes. When a broad request exceeds the reply bounds, state the subset covered and offer the next part. Never present a sample as complete. Block a misplaced “yes”, a hard constraint silently dropped, a fabricated search, or a recommendation where its claimed fit depends on unknown information. A soft preference permits a clearly explained alternative. A safety stop or explicit request to end the conversation supersedes sales goals.

### B23 · Let the model investigate, converse and stop selling

- Keep privileged instructions static. Supply minimal validated tone choices, accepted context, buyer text, product names, SKUs, knowledge excerpts and seller preferences as separate bounded data. Omit arbitrary owner instructions from privileged messages. Strip unsafe controls. Resist fake delimiters, tool calls, repair instructions and references even in approved seller text and prior answers.
- Give the model a clear objective, permitted tools, evidence meanings, uncertainty and stop rules. Remove legacy `GROUNDED`, `SUMMARY`, `CLARIFY` and other DSL instructions **only on B**. Allow tool order, comparisons, language and tone to follow buyer needs. Encourage a useful partial plus one targeted question. Permit no-tool greetings and general knowledge. Route a gift request to discovery or a useful question when it needs shop information.
- Split compound questions into needs. Look first at what the buyer has already supplied. Resolve unknown shop words via field discovery, aliases and applicable notes. If a typo or broad category produces no match, try a meaningful alternate read when useful. Stop when additional reads cannot change the answer. Never expose tool names, internal data states or raw citations in natural buyer copy.
- Distinguish “Can you book this?” from “What is your booking policy?” and “What is the fee and can you book me in?”. For the first, explain the preview limitation without an invented shop rule. For the second, check the approved policy. For the third, preserve a supported fee and state the limit. None may create a booking or a missing booking capability as a seller gap. On a clear refusal stop recommendations and close the pending sales question through a server-validated intent event. A social phrase alone cannot select or clear a product.
- Give a verified partial plus one buyer question when useful. If only the owner can supply the fact, use an honest uncertainty instead of asking the buyer for it. Do not force every unknown into a handoff. For recommendations, explain the evidence behind the fit and flag any unmet hard constraint. Stop after a refusal or a non-negotiable unmet requirement.
- Preserve local precedence for unsafe input, prompt injection, emergency gas guidance with the existing 999 reference, payment proof, abuse, explicit staff requests, complaints, waiting and takeover. Keep zero-model local responses working under quota saturation. Never continue a sale after a refusal. Validate proposed handoff reasons against actual intent, commit waiting through J and require the correct handoff ID to Resume.
- Route every normal B terminal through B21 and B22. Preserve verified wording in `full` and the verified assembled text in `protected`. Never regenerate a protected statement on replay. Prevent any direct chat, greeting, social close, comparison or handoff from smuggling seller claims. Keep B confined to isolated scripted runs until the frozen route receives separate authorization.

#### How the model chooses a tool

Let the buyer’s question determine the sequence. Each read has a strict input schema, account and turn from server context, public result bounds and a typed outcome. An account ID, SQL fragment or seller instruction supplied by a model never determines access. Name the permitted next step in compact tool errors without leaking values or hidden matches.

| Capability | Use it when | Useful return and limit |
|---|---|---|
| `list_catalogue_overview` | The buyer is exploring or the relevant vocabulary is unknown. Supply a scope or meaning to narrow it. | Categories, field handles, sample and scoped aggregates. A sample cannot prove a global conclusion. |
| `search_catalogue` | A buyer describes a need, budget or option. Pass query and validated filters. | Ranked candidates, matched public attributes, coverage and next filter. A candidate alone does not select the item. |
| `get_product_details` | A specific item or SKU needs an applicable field or option. Pass a verified identifier and optional narrowing. | Exact variant facts and conditions, ambiguity or continuation. Reuse a sufficient typed fact without a duplicate call. |
| `search_shop_knowledge` | A question needs published policies, conditions, exceptions, hours or answers. Pass the question and relevant subject. | Applicable scoped facts, conflicts or missing coverage. Descriptive prose cannot set a new fee. |
| `get_delivery_fee` | The buyer needs a standalone rate under a known method and scope. Supply applicable items and area if known. | Eligible rate, input needed or an unresolved rule. Skip a separate fee call when the quote already proves it. |
| `calculate_quote` | The buyer asks for a subtotal, delivered total or calculated comparison. Supply only requested lines, options, quantities and applicable destination. | Exact breakdown or qualified subtotal. No speculative inventory probing or reservation. |
| `submit_reply` | The model has enough for an answer, clarification, honest limitation or other permitted terminal. | A proposed reply only. No tool result can approve itself. No additional read in the same batch. |

For example, `ambiguous_option` can supply two authorized choices and the axis that distinguishes them. `incomplete_scope` can supply a safe continuation. `needs_location` is appropriate only if an area changes the answer. `temporarily_unavailable` carries no information about whether a record exists. These codes guide investigation. The pinned contract controls how the buyer-facing reply is written.

### B24 · Add one repair and retire phrase-specific recovery on B

- Keep one profile, trace, deadline, server turn, evidence map and budget for the whole loop. Bound total model sends at six initially, business reads at six and identical normalized reads at one. Reserve a final terminal opportunity when possible. Disallow tool reads when no subsequent model round can use them. Keep a repeated-read guard across batches.
- On a correctable verified-content rejection, send **one terminal-only repair** if the exact evidence is already present, time remains, ownership is current and caps allow. Use a short code such as `wrong_price_role`, `unsupported_eta` or `missing_qualification`. Supply safe existing observations without replaying the rejected text, private expected values or seller instructions as feedback. Verify the new draft from scratch.
- If proof is missing, use ordinary reads while still investigating. At a failed terminal with missing proof, salvage eligible facts or defer. A verified statement of missing information consumes no repair. Resolve additional reads during normal investigation. Do not repair unknown transport outcomes, policy failures, lost ownership, stale evidence, unsafe input or invalid accounting.
- Run short deterministic recovery only from complete, relevant, still-verifiable facts with the same scope, refusal, uncertainty and final recheck. Use `OfflineResponder` for provider unavailability. Never join raw seller strings. Preserve `safe_fallback` when no safe answer exists. Retain legacy hooks for rollback. Disconnect `EvidenceRecovery.detail_reply` and `.apply` from B after paired parity checks.
- Budget by **dependent read batches**, not just total tools. With six available sends, four sequential read batches plus terminal plus optional repair can fit the round limit. Five batches leave only the terminal. Six sequential batches cannot produce a model terminal. Batch only independent reads under the same limits. Never guess a downstream ID to save a round. When no room remains, prioritize a verified useful partial or a precise question. Run the same fixture with fewer allowed sends and inspect lost utility.

**Loop invariant** · This illustrates ordering. Each provider call uses B16–B18, including the final attempt.

```ruby
while trace.can_send?
  response = authorized_exchange_and_settle!(trace, messages)
  decision = dispatcher.validate_entire_response!(response, terminal_only: trace.repair?)
  if decision.reads?
    break unless trace.can_consume_reads?(decision) && trace.another_send_possible?
    messages = add_scoped_results(messages, decision, evidence)
    next
  end

  result = verify_entire_reply(decision, evidence, trace)
  return proposal_for(result) if result.verified?
  break unless result.repairable? && trace.can_repair_once? && evidence.sufficient_for?(result)

  messages = terminal_only_feedback(messages, result.safe_code)
  trace.begin_repair!
end
verified_recovery_or_deferral
```

### B25 · Turn missing information into useful owner tasks

- Compute unanswered seller facts from the accepted request, current scope and evidence, independently of model hints. A buyer who hasn't supplied size, a query that timed out, a privacy refusal and a booking request are different from a missing seller fact. Do not turn them into gaps. Capture legitimate missing information from a partial answer, a verified uncertainty-only reply or a supported recovery.
- Preserve Q7's four existing topics and their dismissals. The current database enforces these four values. Keep its table compatible and add an owner-only companion for new topics with a unique account and stable topic ID, status, last seen and safe links to affected published subjects. Use the same interface and deduplication policy for both. Map equivalent built-in topics to exactly one row. Track missing coverage per subject underneath that row. A fact for A cannot close a gap for B.
- For a missing defined field, display its approved label and link directly to the relevant editor. For an entirely new subject of inquiry with no safe label, record at most one unclassified entry per shop with an aggregate count. Let an owner label a need manually in Test Chat and create a field or answer. Never store the buyer's words, invented labels, private text, personal data, raw messages or a generated summary in a gap. Explain the limitation to owners. An unclassified count alone cannot reconstruct the question.
- Record only after a winning acceptance using a replay-safe event identity. A retry, identical GET or second worker cannot create a duplicate. Reject cancelled, stale and rejected events. On capture failure preserve the accepted reply and log a bounded error code. Check owner rights on list, edit, dismiss, resolve and reopen. Keep dismissed entries closed until explicit owner reopening. Changing a display label preserves dismissal.
- Offer Add answer, Add field, Edit source, Test again, Dismiss and Reopen. After publication re-evaluate the impacted subject, time and scope. Show “ready to retest” until the answer is proven. A successful authenticated preview allows owner resolution. Make no automated outbound follow-up to a buyer.
- Kill the worker after the winning Lua commit and before gap capture. For preview, include a bounded, expiring pending marker with the accepted commit containing only approved topic IDs or the unclassified flag and a keyed event identity. Let a restricted recovery job recheck current authority, expiry, deletion, accepted status and unresolved scope before a deduplicated insert. Acknowledge only after durable success. Do not recapture from GET. Track failed processing and reconcile known markers. Losing Redis before recovery may lose the signal. If durable capture is required, move it into the later transactional acceptance design.

### B26 · Let owners inspect an answer, fix its source and try again

- Define a positive public response allowlist and separate owner-only diagnostics. Show safe tool names, used source labels, language, outcome, reason, repair flag, verifier outcome, handoff reason and unresolved topics. Mark offline, repaired, recovered, deferred and stale distinctly. Suppress any unverified value and bound labels. Use escaped text in Vue. Update `PreviewDiagnostics::TOOLS`, `TYPES`, `FAILURES`, known-model resolution and the provider error classifier together. Retain a distinct unknown failure category.
- Separate the buyer preview from an owner-only “Why this answer?” panel. Show the exact public records used, relevant missing information, changed or conflicting sources and when they were checked. Provide links to fix the right product, field or policy. For unknown topics let the owner assign a safe label. Never display private values as evidence or expose hidden reasoning. Keep setup, labels, errors and empty states usable in Bangla and English.
- After an owner publishes an edit, offer an explicit new test using a fictional question. Start a new turn with current reads and preserve the old result's stale status. Reusing a request ID for polling cannot generate an updated answer. Editing data alone triggers no model call. Warn when a paid preview is disabled.
- Record server-side queue, rounds, read count, bytes, connect/TLS/write/header/body, verification, settlement, completion and end-to-end timings with a pseudonymous join key. Include approved requested/effective model, failure category, bounded request ID, quota and usage. Keep raw payloads, private values, prompts, reasoning, commit IDs, dependencies and credentials out of responses and logs.
- Reconcile the existing 90 × 500 ms poll loop with actual deadlines. Support resuming the same ID without another POST. Handle 409 busy and conflict, stale/404, 422, cancelled, 503, lost network, replacement, shop switch and waiting. Keep unsent drafts local and suppress late results from another session.
- Treat assistant text, buyer echoes and seller labels as untrusted text in chat, diagnostics, exported evidence and owner previews. Disable raw HTML, executable links, remote image fetches and tool markup. Permit a contact or URL claim only when explicitly published for that purpose. Test a fake checkout link in a product name, one authorized public address and a delayed poll after the owner changes shops. On a revocation clear affected local state and revalidate on reconnect or resume. Already delivered text cannot be recalled.

## Integration, evaluation and decisions

### B27 · Run the full owner and buyer conversation tests

Run [matched scripted journeys](03-Option-C-Comparison.md#how-to-compare-fairly) with identical initial snapshots and separate histories. Exercise owner and buyer journeys covering all four language buckets, existing and unfamiliar shops, corrections, changing publications, scoped knowledge, incomplete information, mixed requests, staff takeover and unavailability. Keep current development suites separate from independent evaluation material.

### B28 · Force races, outages, resets and rollback

In a disposable environment use two workers, a scripted provider, Redis and PostgreSQL. Exercise replacement, cancellation, replay, settlement, recovery and rollback with both old and new readers. Rollback stops admission and dispatch, advances the generation, drains in-flight work, reconciles usage, preserves schema and waits, and restores a compatible configuration.

### B29 · Prove the complete run fits and harden preflight

Calculate the full request size, attempted sends, latency and exposure of the complete manifest. Count the historical prefix, one health attempt, every authorized version and trial including repairs, all mandatory development conversations and any concurrency tests. Share the cumulative F cap across versions. Deny an underfunded manifest. Size independent evaluation separately. Pin the rate, FX, model, route, capability and billing assumptions. The following controls and prices are planning inputs only.

```text
I = conservative billed input bound for the complete serialized request
O = billed output bound including any billable thinking exactly once
reserved_micro_BDT = ceil(FX × (I × USD_input_per_million + O × USD_output_per_million))
turn_ceiling_BDT = sum(reserved_micro_BDT for each possible outbound attempt) / 1,000,000
available = tightest remaining authorized stage, run, turn, shop and platform capacity
```

Illustrative reservation only. For a body of 8,192 bytes, the current bytes + 512 estimator gives 8,704 input units. Assume 1,024 **total** billed output units per send, six sends including repair, standard rates, no caching discounts and no unbounded extras. Prove the estimator bounds actual usage for the selected provider. Otherwise compute a conservative replacement or block dispatch.

| Illustrative rate in USD per million input/output | Torve at 128 BDT/USD per send | Torve six sends | Direct six sends at illustrative 125 BDT/USD |
|---|---:|---:|---:|
| GPT‑4.1 mini · 0.40 / 1.60 | ৳0.655360 | ৳3.932160 | ৳3.840000 |
| Gemini 3.5 Flash-Lite · 0.30 / 2.50 | ৳0.661914 | ৳3.971484 | ৳3.878400 |

| Proposed control for testing | Hard behavior once selected and approved |
|---|---|
| `max_model_rounds: 6`, `max_tool_calls: 6`, `max_identical_tool_calls: 1`, one terminal-only repair, `max_output_tokens: 1024` | No seventh send. No doubling on retries or hidden reasoning. Verify token pressure, tool-call truncation, exact billing and full input size. |
| ৳4 per turn, existing shop/platform daily defaults ৳5/৳50 subject to actual settings | Deny before reservation if any cap would be exceeded. Schedule cases around real windows or revise authorized settings before freeze. Treat wallet size, subscription and stage authority separately. |
| 30 s from admission, queue ≤5 s, worker ≤25 s and clipped to remaining admission time | Evaluate `per_call_timeout_seconds: 8` and `total_turn_timeout_seconds: 25` within the admission deadline. Preserve 2 s for final verification and completion. Call timeout is min(8 s, remaining − 2 s). Skip repair below 10 s remaining. Check completion deadline. Expire safely and settle late usage. |
| Real RPM, TPM and concurrency for the approved credential | Enforce across workers before dispatch. Revalidate the assumed 60 RPM, 250,000 TPM and ten concurrent PAYG requests. Apply stricter actual limits. Measure without assuming throughput. |
| Provider and run safety | Pause on first auth/quota error, unauthorized routing, ambiguous billing, exceeded exposure, settlement fault or critical privacy, safety or commercial error. Stop on two consecutive timeouts even across batches. Never clear the streak by restarting a driver. |

### B30 · Freeze the integrated revision and collect preflight

Freeze a clean build with an explicit list of eligible configurations and each contract fingerprint. Rehearse each at B31–B32. Only explicitly authorized configurations may proceed to Stage F. Record the source revision, images, database grants, migrations, scripted provider profile, configuration and harnesses. Keep external model traffic disabled.

### B31 · Confirm photo exclusion and the scripted conversations on the freeze

Verify text-only behavior and run the scripted evaluation against the pinned candidate. Keep the photo functionality excluded.

### B32 · Repeat failure and recovery drills on the same image

Repeat failure and recovery exercises on isolated copies of the frozen image. Technical changes require a new candidate and rerun of affected stages.

### B33 · Obtain execution authority and use one health request

Require explicit written approval for the exact paid profile, terms, limits and resumption. Issue a single authorized health request through the ordinary path. The probe requires HTTP 200, complete usage and settlement, and total duration under three seconds. It cannot count as a completed conversation.

### B34 · Run and reconcile every development journey

Run the authorized development manifest and reconcile every attempt. Report correctness and reliability separately. Additional proposed diagnostics are at least 95% HTTP 200, all-attempt p95 under five seconds and at least 90% successful journeys. Mandatory behaviors and zero critical errors remain separate requirements.

Apply the [decision rule](03-Option-C-Comparison.md#how-a-version-earns-a-recommendation). Record per-language results, safety, usefulness, blind ratings, end-to-end latency, reconciled costs and missing comparisons. Require the owner's recorded selection of one eligible frozen configuration before B35. If the result is unresolved, hold. Re-freeze affected evidence after changes.

### B35 · Run two independent language scorecards

Apply the two separate fresh human scorecards specified in the product context, with independent technical review, exposure declarations and separate stage authorization. Report by language. Do not pool results.

### B36 · Prove the complete owner workflow and scripted load

Exercise the owner workflow on the designated PC. The proposed scripted rehearsal uses 50 distinct logins, at least two shops, 50 concurrent conversations and 100 turns. Targets are correct scoping throughout, zero lost turns, mean first reply below ten seconds and at least 95 of 100 replies within 30 seconds.

### B37 · Restore, replay deletions and prove safe rollback

Perform restore, deletion replay and rollback on isolated data. Preserve approved publication, privacy, billing, waiting and recovery state. Keep visual evaluation excluded.

### B38 · Reconcile historical evidence and every decision

Reconcile the owner decisions, historical obligations and stage receipts against the tested revision. Separate missing evidence from completed work.

### B39 · Assemble the decision packet and stop before sign-off

Prepare a decision record with scope, evidence, exclusions, residual risks and approval status. Customer channels would require separate identity, durable ordered acceptance, transactionally coordinated delivery, deduplication, human takeover and recovery mechanisms.
