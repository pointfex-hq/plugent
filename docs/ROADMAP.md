# Next work

Pass 5 achieved 10/15 strict historical passes and 7/18 on the Bangladesh development set. [Pass 6](../tools/agent/pass6/README.md) changes constraint feedback, quote clarity and the read-only role. After separate spend approval, compare both Gemini models on the same 18, then the historical 15 on Flash and, budget permitting, Lite. Preserve frozen grading. Check unsupported offers, confidentiality, price fidelity and stock loops independently of aggregate grades. Defer few-shot examples and new presets.

Owner Test Chat Agentic retrieves published evidence before generation and supports paged product and policy results, public attribute filters and variant-aware price sorting. Keep the comparison baselines unchanged. Stabilization Pass 1 adds scoped preview history, numeric SKU resolution, field label round-tripping, cutoff recovery and partial tool batches. Pass 2 adds selective detail reads, scoped policy searches, independent scan and return flags, and bilingual calculator diagnostics. Live evaluation requires separate authorization. Compare real consecutive turns separately from seeded history. Measure answer quality, tool use and cost independently of offline retrieval coverage.

Agentic comparison · Prioritize Agentic. Keep RAG 5 and Verified as comparison baselines. The following results are from the earlier five-profile run. The offline matrix includes the independent model-led path. The expanded regression run exposed two settings contract failures and one outdated RAG selector stub. Moving preview_mode outside test_chat and updating the shared selector test preserved existing policy behavior. A temporary layout fixture also needed the metadata change. Final offline run passed with 779 Rails examples (six pending), 109 frontend tests, 29 scoring runs with 487 assertions, six Node tests and 16 preflight checks. English and Bangla mode labels and warnings fit a 375 px container. Live evaluation remains unapproved. See the [three-mode protocol](universal-live-scenarios.md) for the ten-case pilot and separate wider suite.

Universal follow-up revision 6 covers published vocabulary, variant constraints, quantity binding, accepted context and Owner review of incomplete replies. The first offline run found five regressions in lookup and context handling. The next run found six failures involving premature detail reads. Size-constrained requests now leave the initial variant query to the model. Final disposable offline run completed with 771 Rails examples, zero failures and six pending, 103 frontend passes and 29 additional runs with 487 assertions and no failures. Five selector and scorecard tests and 16 preflight checks passed. The [expanded comparison](universal-live-scenarios.md) is planned only.

[Universal Test Chat](universal-turn-plan.md) · Phases 1–3 cover diagnostics, shared acceptance checks and limited recovery. Phases 4–6 add compact discovery, open-ended uncertainty, published field checks and accepted buyer corrections. Phases 7–9 add expiring calculator previews, read-only confirmation, focused calculator recovery and localized Owner feedback. Phases 10–12 add Platform Admin counters, four-mode scripted comparisons, a paired cost scorer and a smaller stable prompt. The 60 development inputs exercise offline contracts. Their semantic decisions and the [live pilot](universal-live-scenarios.md) remain unverified. Channel integration and real orders remain deferred.

Offline batch 4 results · The first matrix assertion incorrectly prohibited independent recovery after a forged draft. The corrected assertion requires rejection of the invalid reference and a successful matching published detail read for any recovered source. The final run reported 767 Rails examples, zero failures and six pending (five MFA cases and a live Groq check). All 103 frontend tests, 29 scorecard runs with 487 assertions, four Node checks and 16 preflight tests passed. Isolated English and Bangla trace panels fit 375 px. The [scripted comparison](universal-turn-plan.md#offline-comparison-evidence) covers 720 turns. Live API authentication, billing, response quality and end-to-end latency remain untested. No live switch or channel work was performed.

Offline batch 3 results · Two older scripted quote cases assumed a buyer quantity of one. The successful paths now specify the quantity and the original ambiguous rehearsal verifies clarification without a proposal. The rerun reported 763 Rails examples, zero failures and six pending (five MFA cases and a live Groq check). All 103 frontend tests, 29 scorecard runs with 487 assertions and 16 preflight tests passed. At 375 px the English and Bangla quote panels had 341 px of usable and scrollable width. In isolated Edge markup Tab focused the button and Enter and Space activated it. Component tests separately verified the same-turn GET, suppression and expiry. No signed-in dashboard or live provider verification was performed.

Offline batch 2 results · The first run found nine failures from treating list-shaped tool data as a catalogue object. Restricting compaction to structured rows fixed those failures. The rerun reported 758 Rails examples, zero failures and six pending (five MFA cases and the opt-in live provider case), 100 frontend tests passed and 29 scorecard runs passed with 487 assertions. All 16 preflight tests passed. At 375 px the rendered English and Bangla trace panels each had 343 px of usable and scrollable width. This isolated layout check does not cover a signed-in dashboard. See the plan for remaining coverage limits.

Offline batch 1 results on codex/universal-agent-engine · The first run exposed an incorrect scripted assumption about prefetched details. After modelling the explicit lookup, Rails reported 752 examples with zero failures and six pending (five MFA cases and live Groq). Frontend passed 100 tests, Ruby checks passed 29 runs with 487 assertions and preflight passed 16 tests. The isolated English and Bangla trace panels fit a 375 px layout. Full signed-in mobile behaviour, live answer quality and provider costs remain unverified.

**Search and prompt caching** · Branch `jihad/search-and-caching` implements [the plan](SEARCH-AND-CACHING-PLAN.md) except the live measurement. On the fictional evaluation set, catalogue recall@5 rose from 0.547 to 0.641 with spelling match and to 0.734 with meaning match. Knowledge recall rose from 0.393 to 0.429 and 0.607. No-answer questions gained no wrong hit. With the encoder off, results equal the spelling-match figures. Prompts keep a stable prefix. Cached prompt tokens appear in Test Chat and settle at an optional cached rate, while reservations stay at full price. The disposable regression at `10f8b4c` ran 729 Rails examples with 0 failures and 6 pending (five MFA skips and the opt-in live Groq test). All 99 frontend tests, 29 Option B checks and 14 preflight tests passed. These are local results with fictional data, not customer readiness.

Relaxed and RAG previews remain optional comparison tools. Retrieval can miss relevant products. Measure coverage, cost and latency before choosing retrieval limits. Neither preview may advance accepted memory.

Open work on this branch: the A7 live cache measurement needs separate written approval and caps. Its steps are written in the plan. The schema owner has to sign off migrations `20261221090000` and `20261221100000` and their `indexer_write` and `llm_platform_budgets_super_admin_read` policies. The 0.83 meaning floor needs a recheck on more shops and real questions. Banglish and Bangla-script questions gain least. `get_delivery_fee` matches area names anywhere in the location text (see the plan).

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
| B25–B26 correction | Turn gaps into owner tasks, edit the source and recheck. | Jump from the answer to the exact seller field, correct it and retry. |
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

[Catalogue Phases 1 and 2](catalogue-agentic-plan.md) cover wide CSVs, dynamic details, Owner review, SKU updates and published product previews. [Phase 3](catalogue-agentic-plan.md#phase-3-agentic-preview) adds isolated Owner-only preview context, privacy changes, option matching, delivery checks and partial quote results. The [pilot follow-up](catalogue-agentic-plan.md#pilot-follow-up) adds category recovery, payment reference minimization, shop dates, conditional quotes and provider wait notices. Live evaluation requires separate authorization.

Phase 2 follow-up covers mobile menu clearance, Bangla catalogue errors and sidebar labels, lint cleanup and translation parity. See the [offline results](catalogue-agentic-plan.md#phase-2-follow-up).


### Pass 3 comparison · 2026-12-24 UTC

Completed the Owner diagnostics and Agentic configuration pass. The two previously drifting English cases switched to English. A seeded option correction still failed, the model inferred an unauthorized discount and offered unsupported lookups. Preserve these as evidence. Evaluate narrower capability wording and the reliability of corrected choices independently before customer use. Do not tune to these examples. The live replay is closed.
