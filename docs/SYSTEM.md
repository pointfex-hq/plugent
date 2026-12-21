# Plugent system map

[The master implementation prompt](MASTER_IMPLEMENTATION_PROMPT.md) sequences the S01–S07 transformation with the protected runtime as control. Actual work and gates are tracked in the execution ledger below.

**Implementation revision, 2026-12-21:** [The execution ledger](specs/assistant/IMPLEMENTATION_STATUS.md) records partial offline work on `naim/beta-planning-implementation`. Winning Owner Test Chat turns can be recorded in PostgreSQL and safely reloaded without restoring an old session. Forced RLS and SELECT/INSERT-only runtime grants protect that projection. Multilingual intent-aware outage replies default off, following verified recovery. Policy statements retain separate conditions/exceptions; opt-in full-body reads use the existing bounded dispatcher. Attempt/byte accounting keeps unmeasured retry usage unknown. [Sales resilience](specs/assistant/SALES_RESILIENCE.md) distinguishes these paths from pending durable accepted memory, inquiry lifecycle, outbox, response cache and mock channel core. Same-session displayed-choice binding, explicit add-on preservation, remembered budget and unresolved-subject suspension use the existing accepted-turn writer. Eleven scripted conversations exercise 48 buyer messages against real tools. Existing Test Chat authority, B09 publication and accepted-turn checks remain in use.

[S07 token efficiency](specs/assistant/S07_TOKEN_EFFICIENCY.md) records source-based opportunities in prompt ordering, repeated tool schemas/results and context selection. Stable prompt ordering has a small measured byte reduction; the other experiments and provider token/cost claims remain pending.

**Current versus target:** This map describes the implementation at the `6b61d8e` planning baseline: an Owner Test Chat preview with bounded Redis accepted memory, approved catalogue/knowledge reads, provider and quote tools, and automatic evidence checks. Its uncertainty referral can end a preview without a real buyer-channel handoff. The [channel-neutral assistant foundation](CHANNEL_NEUTRAL_ASSISTANT_FOUNDATION.md) proposes durable per-buyer context, validated rewriting, hybrid retrieval and two distinct caches behind a shared turn contract. In that target, supported AI answers and recommendations are sent automatically; human handoff is selective. Messenger, WhatsApp and website delivery have not been activated by the plan.

The [spec-driven architecture](SPEC_DRIVEN_ASSISTANT_ARCHITECTURE.md) records current answer bottlenecks as hypotheses, selects data/retrieval techniques and defines the implementation contract. [S01–S06](specs/assistant/README.md) and their [shared contract supplement](specs/assistant/CONTRACTS_AND_GATES.md) are proposed. Revision 2 specifies separate pending shopping deltas and confirmed transport receipts, scoped retrieval coverage, index/cache lifecycle and operational gates. These are not descriptions of current runtime behavior.

Offline selection compares buyer words with published field labels, including limited English suffix variations. A broad routing hint alone cannot select stock or price.

The correction step accepts the same terminal tools as the original reply, without allowing more business lookups. It runs even after nonempty searches with no claim references. Rejection logs contain fixed stage categories and evidence availability. Custom clarification topics use the generic detail category.

From the first round, the model can finish with `report_uncertainty` even if no claim references exist. Empty arguments or rejected uncertainty wording can use a localized Owner referral without a second send. This response carries no shop sources and does not update accepted shopping memory.

`QuoteRequest` checks calculator lines against recognized quantities, SKUs, destination and accepted cart constraints. Mismatches withhold the totals. Recovery after a provider failure can reuse a single current quote with explicit SKU counts and destination. The normal publication and stale-turn checks still apply.

Owner Test Chat can supply fresh product detail evidence before generation or after a complete search with one exact name match. Calls default to 20 seconds within a 60-second turn. Browser polling covers the queue and the turn. Recovery resolves current references through the same verifier and leaves publication and accepted-turn checks intact.

Catalogue import matches normalized headers and shop aliases. Only accepted preview rows can be selected for visibility. The shop publisher still controls assistant access to approved fields.

See the [True Agentic AI upgrade plan](true-agentic-upgrade-plan-by-orion.md) for proposed interfaces and the two reply contracts under comparison.

## Implemented in the source snapshot

The Rails application and Vue dashboard share PostgreSQL, Redis and Sidekiq. All paths below are relative to PlugentBrain. Use the text preview with fictional shops. See [transition checks](TRANSITION.md) for local browser and database results. The default local stack is offline. The optional live overlay mounts a private profile into Sidekiq and gives that worker outbound access. Accepted cart memory holds item and variant IDs, quantities and a normalized locality. CalculateQuote rechecks published lines and the time-limited CartOffer policy.

| Area | Start in | Responsibility |
|---|---|---|
| Shop workspace | app/javascript/dashboard/routes/dashboard/plugent/ | Setup, ShopFields, Catalogue, CatalogueDetails, CatalogueImport, KnowledgeIntake, KnowledgeScope and TestChat |
| Answer preview | app/services/plugent/published_shop_data.rb and app/javascript/dashboard/routes/dashboard/plugent/AnswerPreview.vue | Owner-only live view of eligible products and knowledge, confirmed delivery fees when no eligible delivery policy takes precedence, private counts, gaps and editor links |
| Publication version | db/plugent/publication_version_schema_v1.rb and app/services/plugent/assistant/agent/evidence_rechecker.rb | Tenant version bumped by seller-data table writes and checked again before displaying assistant answers |
| HTTP access | app/controllers/api/v1/accounts/plugent/ | Session, account scope, revision checks and owner actions |
| Tenant boundary | app/services/plugent/shop_context.rb and db/plugent/ | Locked membership and account, transaction-local identity, grants and forced row policies |
| Seller data | app/models/plugent/ and app/services/plugent/ | Setup, products, services, variants, typed fields, import mapping, knowledge scopes and validity |
| Assistant | app/services/plugent/assistant/ | Runtime, tools, provider router, spend controls, evidence recheck, memory and handoff |
| Execution | app/jobs/plugent/preview_turn_job.rb | Worker claims, replay, suppression and accepted response |
| Search | app/services/plugent/assistant/tools/ and app/services/plugent/search_index.rb | Exact, keyword, spelling and meaning match inside the catalogue and knowledge tools, and the meaning index |
| Platform | app/controllers/super_admin/plugent_llm_controls_controller.rb | Separate platform-level controls and today's prompt cache hits |
| Persistence | db/migrate/, db/schema.rb, db/plugent/ and config/initializers/monkey_patches/schema_dumper.rb | Existing database upgrades and reproducible fresh loads |

TestChat.vue sends an owner-scoped request to TestChatController. Admission checks identity, retries and replacements before queueing PreviewTurnJob. The job rechecks access and policy and calls AgentRuntime or the limited offline responder. Tools read approved shop data under a restricted assistant context. The host rechecks evidence before committing accepted state. The agent cannot authorize a new price or a private fact.

The provider proposes ordered conversational text and evidence references. Rails screens the text, resolves references from the current turn, and renders the verified statements as separate blocks. Safety stops and outages keep their deterministic fallback. The full semantic verifier remains roadmap work.

Delivery areas use config/plugent_delivery_zones.json. The pilot list is intentionally partial. Require an exact normalized, qualified match. Clarify ambiguous or unmapped locations. Bind quotes to the intended item, variant, quantity, destination and current revision. A size-only variant can inherit a verified product colour when no published variant for the item has a colour option. An ambiguous budget or policy triggers a clarification repair before an Owner referral.

The assistant can discover published categories and custom field keys with `list_catalogue_overview`. Structured search can require exact option values, price and stock on a single variant row. Discovery results require detail reads or a quote to support buyer-facing claims.

## Current engineering boundary

B01–B03 established a fictional offline comparison, preview ownership, replay and interruption controls. B04–B07 added shop vocabulary, private variant identity, flexible setup, editing and CSV mapping. B08 introduced knowledge scopes, validity, fee confirmation and schema restore fixes. B09 adds an Owner comparison page and a separate publication process.

### B09 publication

The original seller tables hold edits. The five `plugent.live_*` tables hold the last approved snapshot. AssistantContext and legacy retrieval select snapshot models through Plugent::Facts. A restrictive database policy blocks assistant reads of draft tables. Public response builders select fields separately from Owner warnings and draft data. Snapshot rows are internal records, never model input or API payloads in their entirety.

`PublicationChange` signs the actor, shop, versions and both preview projections. The API recomputes the review under a shared transaction lock and returns HTTP 409 for stale confirmations. A successful POST queues one request per shop. The dedicated publisher checks active Owner membership, a five-minute expiry and the expected version under an exclusive lock before replacing the snapshot in one transaction. The SQL function trusts a request submitted by the authenticated application. It does not independently verify the HTTP signature. Protect the runtime database credentials and the application authentication boundary.

Source triggers advance the revision for imports, bulk edits and deletes. Hiding or withdrawing data can invalidate the live copy immediately. Test Chat captures the version before generation, checks evidence again under a shared lock through Redis acceptance, and rechecks on replay. Live AI and photo matching remain disabled locally.

The Compose publisher receives only a restricted database login. Only that role and the database owner can consume requests locally. For other deployments provision an equivalent separate identity with schema usage and execute on `plugent.consume_publication()`. Keep the migrator out of web, worker and publisher services. After upgrading, run the full startup command and have each Owner publish the initial draft.

Owner is an account administrator. Platform Admin uses the separate SuperAdmin area. Existing agent rows remain in storage for compatibility. The transition removes Plugent catalogue access and invitation controls for those roles. Shared inbox internals still need a separate compatibility test. Never treat a platform login alone as a shop membership.

The local Compose network blocks outbound application traffic. Photos are explicitly disabled for web and jobs, while the encoder and its tests remain available. Messenger is disconnected from this preview. No customer launch or live-provider result is implied.

[Roadmap](ROADMAP.md) · [Local run](../README.md)

## Search and prompt caching

`search_catalogue` and `search_shop_knowledge` rank exact SKUs, then keyword matches, then close spellings (`pg_trgm`), then meaning matches, merged by reciprocal rank. Results stay candidates. Claims still need product details, a knowledge reference or `calculate_quote`.

Meaning match uses the optional encoder in `docker/plugent-text/` (multilingual-e5-small, 384 dimensions) through `Plugent::Assistant::TextEncoder`. It is off unless `PLUGENT_TEXT_ENCODER_URL` is set. The launcher adds the encoder and sets it when the private `local.json` names a model volume in `textModelVolume`. `Plugent::SearchIndex` embeds published public text into `plugent.search_embeddings`, keyed by shop, record, revision, model and content digest. That table is outside the publication-version trigger. Search joins the live row on ID and revision and rechecks the digest, so an old vector never matches changed text. A meaning match needs a similarity of at least 0.83. Owner writes queue a debounced index job, and a reconcile job runs every ten minutes. The index job writes under the `indexer` runtime role. The assistant role only reads vectors.

Each search records how its rows matched as counts in the trace, without text. Test Chat shows them. **What can Plugent answer?** shows whether meaning search is off, waiting or up to date.

Prompts keep a stable prefix for provider caching: fixed rules, shop settings, history, a per-turn system message, then the buyer message. Lookup rounds send the same tool list, the correction round stays final-only and repair feedback goes last. Answers and tool results are never cached across turns. Adapters report the provider's cached prompt tokens, and Test Chat shows them. The ledger reserves at the full input rate and settles cached tokens at the profile's optional cached rate. Platform Admin sees today's platform cache-hit percentage and never reads a shop's ledger rows.

## Storage and permissions

PostgreSQL stores shop settings, catalogue items, variants, images and knowledge under the plugent schema. Membership comes from account_users. Web and jobs use gate1_runtime. Setup uses gate1_migrator. Recover PostgreSQL and upload storage together. Redis holds queued jobs and short-lived preview state.

Inbox setup adds the signed-in Owner without replacing old members. New inbox memberships require a shop administrator. Team records remain readable for existing conversations. Team management routes, staff selectors and assignment settings are retired. Platform provisioning requires an explicit administrator role.

Test Chat usage includes photo_enabled. Missing or false hides the picker. The server checks both policy and encoder availability before accepting an upload.
