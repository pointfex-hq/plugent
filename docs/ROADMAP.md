# Next work

**Search and prompt caching** · Branch `jihad/search-and-caching` implements [the plan](SEARCH-AND-CACHING-PLAN.md) except the live measurement. On the fictional evaluation set, catalogue recall@5 rose from 0.547 to 0.641 with spelling match and to 0.734 with meaning match. Knowledge recall rose from 0.393 to 0.429 and 0.607. No-answer questions gained no wrong hit. With the encoder off, results equal the spelling-match figures. Prompts keep a stable prefix. Cached prompt tokens appear in Test Chat and settle at an optional cached rate, while reservations stay at full price. The disposable regression at `10f8b4c` ran 729 Rails examples with 0 failures and 6 pending (five MFA skips and the opt-in live Groq test). All 99 frontend tests, 29 Option B checks and 14 preflight tests passed. These are local results with fictional data, not customer readiness.

Open work on this branch: the A7 live cache measurement needs separate written approval and caps. Its steps are written in the plan. The schema owner has to sign off migrations `20261221090000` and `20261221100000` and their `indexer_write` and `llm_platform_budgets_super_admin_read` policies. The 0.83 meaning floor needs a recheck on more shops and real questions. Banglish and Bangla-script questions gain least. `get_delivery_fee` matches area names anywhere in the location text (see the plan).

S01–S07 offline execution continues on the user-selected `naim/beta-planning-implementation`; [the implementation ledger](specs/assistant/IMPLEMENTATION_STATUS.md) lists real results and failures. Owner transcript recording/history, multilingual outage wording, preserved policy qualifiers, opt-in full-source reads and attempt accounting have narrow local proof. [Sales resilience](specs/assistant/SALES_RESILIENCE.md) maps the supplied prompt to implemented and pending behavior. Next: durable accepted state/outbox and inquiry lifecycle, remaining S01/S03 fixtures, response reuse and mock adapters. The full transformation remains in progress. Provider and customer-channel activation remain separate gates. Multi-message development coverage now includes eleven same-session sales journeys (48 buyer messages); the provider is scripted and real-model quality remains unverified.

**Execution entry point:** [Master implementation prompt](MASTER_IMPLEMENTATION_PROMPT.md) defines the S01–S07 sequence. Partial implementation and actual checks in this checkout are recorded in the execution ledger; most cases and integrated gates remain pending.

**Token efficiency:** [S07](specs/assistant/S07_TOKEN_EFFICIENCY.md) can begin on current offline fixtures: baseline all attempts, then compare concise prompts and focused tool projections. Preserve complete/partial answer quality, exact quotes and language coverage before promoting a lower-token candidate.

**Proposed foundation plan (`6b61d8e` baseline):** [Channel-neutral assistant foundation](CHANNEL_NEUTRAL_ASSISTANT_FOUNDATION.md) defines an AI-first answer policy and an ordered path through a shared turn contract, durable per-buyer state, validated query rewriting, hybrid knowledge retrieval, response reuse, provider prompt-cache telemetry and mock channel adapters. Its usefulness gate rejects needless Owner referrals for verified prices, stock, quotes and grounded recommendations. Buyer ambiguity gets a buyer question; only unresolved Owner facts, explicit human requests and human-only actions get handoff. These phases are proposed until their implementation and offline gates are recorded.

**Spec-driven next step:** Use the [architecture](SPEC_DRIVEN_ASSISTANT_ARCHITECTURE.md) and [S01 answerability spec](specs/assistant/S01_ANSWERABILITY.md) to freeze fictional examples, measure why current answers fail, then compare the protected and full reply contracts without dropping hard evidence checks. S01–S06 in the [spec index](specs/assistant/README.md) now have proposed contracts and case designs; executable fixtures and implementation remain pending. The [shared gates](specs/assistant/CONTRACTS_AND_GATES.md) define compatibility, delivery/memory boundaries, metrics, retention and recovery; the [planning audit](specs/assistant/PLANNING_AUDIT.md) records revision 2 corrections. Record scale, storage and uptime requirements before committing to extra databases or deployment targets.

The regression follow-up corrects size-only variant quotes, rejects competing delivery destinations, and keeps selected-item material and published assembly answers grounded. Rails ran 657 examples with zero failures and six pending. All 94 frontend tests, 29 Option B checks and 14 preflight checks passed. Torve returned HTTP 429 on the assembly request. Plugent used its local fallback and the cooldown blocked the quote request. Both live checks remain open.

Earlier run at b4e68ff. Five focused offline checks covered a Banglish assembly follow-up, explicit price and stock, conflicting attributes and unrelated questions. The frontend regression passed all 94 tests after its resume check was aligned with the current polling budget. Python preflight passed 14 tests. The disposable Rails regression ran 655 examples with 22 failures and 6 pending, including quote, clarification, publication and diagnostics cases. The Option B scorecard ran 29 tests with one failed clarification assertion and one quote-fixture error. The regression results above supersede these counts.

Offline checks now cover different shop vocabularies, inconclusive searches, typed provider text blocks, and correction with verified references. Semantic screening remains rule-based. Live provider behavior still requires Owner verification.

Offline checks cover first-round uncertainty, one correction after an unsupported reply, and an empty policy lookup followed by a referral. Live provider behavior still requires Owner verification.

Test Chat timing and recovery passed focused offline checks. Live provider latency, model wording and unfamiliar requests still need Owner evaluation.

Owner CSV import supports suggested mappings, new attributes and bulk visibility. Verify live answers separately after reviewing and publishing shop changes.

The [full upgrade plan](true-agentic-upgrade-plan-by-orion.md) contains the B01–B39 contracts, examples and failure cases.

## First finish the transition

Use `dev-next` for integration and `main` for reviewed releases. The earlier `dev` branch preserves the pre-cleanup baseline. Review [the transition checks](TRANSITION.md) before merging. Keep both product roles and a functioning UI through every step. Final branding and visual redesign come after the engine.

## True Agentic AI

B09 publication is in progress. Option C is a comparison. One candidate writes the full answer, the other uses server-protected statements for consequential facts. Compare both with the same approved evidence, prices, read tools, memory, budgets and language cases. Preserve the existing preview as the control. Server configuration selects the candidate per isolated run. No winner has been chosen.

**B09 progress** · The Owner can compare draft and published items, variant options, knowledge and delivery fees. An isolated publisher processes revision-checked requests and Test Chat checks for stale facts at acceptance and replay. The migration starts with an empty snapshot. Owners must approve the first publication.

**Local checks on the branch based on PR #118 (`499d3b1`)** · Fresh schema and upgrade, matching SKUs in two shops, changed and revoked Owner approvals, private fields, stale prices, replay and denied runtime grants were checked offline. The Plugent Rails run had 489 examples, zero failures and one live-provider test pending. After adding a second connection to test the final memory lock, the focused suite passed 44 examples. The Vue regression run passed 93 tests. Edge rendered the component with fixture data at desktop width in English and 375 pixels in Bangla. This is local evidence only.

**Local B09 follow-up** · Signed-in Edge checks passed for two isolated Owners sharing an SKU, including 51 products, mobile Bangla and recovery after stopping the publisher. The focused Rails run passed 46 examples, the Owner page passed 6 tests and the expanded isolation run passed 8 examples including a surviving Redis key after alias withdrawal. Part 1 development adds published catalogue discovery and exact whole-variant filters. The local showcase includes itemized quotes, accepted cart follow-ups, scoped policies, a timed percentage rule, sample CSV and opt-in live routing. Real provider behavior awaits an authorized pilot. Independent acceptance and non-local deployment grants remain unverified.

| Work | Engineering result | Visible check |
|---|---|---|
| B09 publication | Separate restricted publisher connection with no ordinary runtime membership. Revision-checked owner publication and tenant version across edits, imports, hiding and deletion. Invalidate prior evidence on changes. | “What can Plugent answer?” shows permitted facts, gaps and links to edit. Draft differences stay private. Changing or hiding a price suppresses stale answers. |
| B10–B12 discovery | Public field projection, exact SKU and unit matching, whole variant identity, browse and narrow. Never merge private identities from identical public labels. | Search and detail cards identify the exact option. Show a clarification when two choices still fit. |
| B13–B15 accuracy | One quote calculator. Bind SKU, quantity, location and seller conditions. Validate scopes, validity instants and uncertainty at retrieval, verification and display. | Show item total, fee, source and unresolved conditions. Two AB-1 units at 950 plus 120 must total 2,020. A numerically identical AB-2 is still wrong. |
| B16–B20 reliability | Durable limits, deadlines, accepted state, corrections, deduplication and suppression after ownership changes. | Owner sees retry, waiting, cancel and resume. Platform Admin sees usage and failures without private content. |
| B21–B24 responses | One terminal contract, bounded tool use, semantic checks and one repair. Compare candidates separately using fictional Bangla, Banglish, English and mixed conversations. | Test Chat explains the answer source, clarification or reason for handoff. Keep unsupported claims out of the answer. |
| B25–B26 correction | Capture genuine unresolved seller-data gaps as Owner correction tasks; keep these separate from buyer handoff. Edit the source and recheck. | Jump to the missing seller field. A supported answer still goes automatically; an Owner task is created only for a real unresolved gap. |
| B27 onward | Integrate, run concurrent workers, outages, restore, replay and performance tests. Record failures and compare quality. Live runs require separate written authorization and caps. | Demonstrate a whole shop journey on two machines, including narrow screens and recovery. |

The Part 1 preview uses model-written conversational wording with protected evidence blocks, localized Owner referrals and recovery of verified itemized quotes. Live verification of these changes, the B15 and B22 semantic checks and independent language evaluation remain pending.

Keep ordinary Rails migrations and versioned PostgreSQL policy helpers aligned. At each step isolate host-specific account, inbox, provider and job dependencies behind narrow interfaces as they are replaced. Remove a dependency only after proving a replacement on both fresh and upgraded databases.

## Parallel work after cleanup

1. The integration owner publishes a small versioned interface and fictional cases for the next step. One person owns shared schema, route and lockfile edits. Everyone starts from the same dev-next revision.
2. Seller-data work owns publication and revision change events. Agent work consumes the public projection and builds matching, quoting and verification against fixtures. UI work owns the owner preview, setup, source cards and correction flow using the same interface. Platform work owns usage controls, job lifecycle, recovery and test automation.
3. Each branch supplies focused tests and a visible demonstration where applicable. Integrate the contract and migration first, then consumers and UI. Re-run the combined suite on a fresh checkout after merging. Fix failures on the integration line before promoting to main. Keep old dev unchanged.
4. A separate Messenger branch can run alongside this work or afterwards. Use a mock transport while the engine is changing. Keep changes out of the owner-preview state store.

## Messenger later

Retain facebookScopes.js, useFacebookPageConnect.js, config/initializers/facebook_messenger.rb, FacebookEventsJob, Integrations::Facebook::MessageCreator and Facebook::SendOnFacebookService. Test signature and Page mapping, duplicate events, echoes and manual replies first. Validate inbound HTTPS and outbound connectivity separately on an authorized test Page. Before enabling automation, add per-inbox opt-in, durable conversation state, outbox, retries, last-second suppression, owner takeover and explicit resume. Never use preview sessions for real recipients.

## Final polish

After the new agent works end to end, revisit branding and navigation. Keep Owner focused on shop, knowledge, conversations, connections and answer quality. Keep Platform Admin focused on service health, providers and spend. No staff workspace. Test desktop and mobile, keyboard navigation, English and Bangla, and loading, empty and failure states.

## Parallel branch contracts

| Track | Owns | First dependency and independent check |
|---|---|---|
| A · Publication | db/migrate, db/plugent, publisher and seller writes | Define B09 data and version semantics. Test upgrades, grants and deletion invalidation. |
| B · Agent | Assistant runtime, tools and language | Consume A’s projection and C’s quotes. Check factual claims against evidence. |
| C · Discovery | Matching, variant resolution and quotes | Use A’s fixtures. Reject ambiguous options and stale prices. |
| D · Product | Vue workspace, locales and owner API presentation | Build against agreed JSON. Exercise desktop, mobile and denied access. |
| E · Reliability | Preview jobs, provider controls, memory and ops/local | Agree on the turn lifecycle with B. Exercise retries and cancellation. |
| F · Messenger | Page connection, webhook handlers and send services | Mock transport. Integrate after E defines durable delivery state. |
| G · Integration | tools/agent, regression fixtures and launcher | Run with fresh and upgraded fictional shops. |

Before parallel coding, G records agreed requests, responses and errors as fixtures beside the tests. A’s proposed public record carries shop, item and variant identity, publication revision, allowed fields and validity. C returns quantity, currency, component amounts, evidence revision and unresolved conditions. B and E agree on request and turn IDs, terminal state, evidence and retries. D handles missing, forbidden, conflicting and expired results. Keep private drafts out of every agent response.

Use the README setup on each PC. Assign each route, lockfile and migration to one contributor per integration window. Split contracts, migrations and consumers into separate PRs. Keep unfinished features behind disabled server flags. Rebase consumers after the contract merges. Resolve conflicts with the interface owner and rerun focused checks before G runs the combined suite.
