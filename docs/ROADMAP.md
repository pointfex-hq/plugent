# Next work

## Agentic-only revision 1

Owner Test Chat now runs one text preview pipeline. [Cleanup verification](AGENTIC_CLEANUP.md) records the offline gates and archive. Use the [setup guide](LOCAL_SETUP.md) on each checkout.

1. Keep the Pass 6 baseline frozen until a new evaluation is approved. Use fictional offline cases for changes to search, stock and partial quotes.
2. Review tenant boundaries, stale requests and cancellation on every release. Measure unknown usage independently.
3. Verify clean-machine installation with an empty image cache and a documented backup restoration drill. Keep the publisher separate.
4. Require separate authorization and capped budgets for any provider evaluation. No customer deployment is approved.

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
