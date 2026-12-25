# Plugent system map

## Agentic-only revision 1

TestChat.vue submits Owner text to TestChatController. PreviewTurnJob rechecks ownership and policy before AgentRuntime dispatches through the Agent orchestrator. The model receives only minimized input and shop-scoped public results. Four rounds and ten calls are the baseline. Unavailable providers lead to a safe fallback. Generated words have no authority to create evidence, durable memory, proposals, orders or handoffs. Old comparison engines are archived locally. See [coverage](AGENTIC_CLEANUP.md).

The dedicated publisher waits for healthy PostgreSQL and checks its function grant. Compose stops it before the database. Resume refuses a worker with a live profile. See [local setup](LOCAL_SETUP.md).

Pass 6 · Agentic Owner previews expose public item names, variant labels and line amounts together. The basket carries totals once. Partial failures keep valid lines separate. Routine reads omit exact inventory. A failed quantity check can expose the available count on that selected row. In-stock alternatives never change a requested line. Diagnosed tool errors use known codes only. The reply remains unverified and cannot execute transactions. See the [offline protocol](../tools/agent/pass6/README.md).

Agentic Owner previews use the same Friendly and Professional personas. Agentic tool definitions carry pagination, initial query limits and scope guidance. TurnTrace keys validated arguments recursively, preserving array order. Only exact, successful and fully shown searches get the complete-read notice. Omitted reads count against budget but can be requested again. The provider dispatch boundary permits a single 503 retry within the existing deadline, with backoff and fresh admission. Ledger attempt numbers include the retry while model rounds do not. Unknown usage retains the full debit. See [catalogue decisions](catalogue-agentic-plan.md).

AgenticContext runs after input minimization and before generation. It probes catalogue and knowledge with minimized text. A unique whole-query SKU or a single fitting candidate scopes the knowledge read. With no candidates it can use an accepted selection. Only a matching accepted variant can narrow that scope. Multi-product requests can use explicit scoped tool calls. Broad results leave follow-up budget for refinement. Partial scans can still supply small ranked sets. Overview is reserved for broad or clipped results. Dispatch applies the same scope, trace, cancellation and byte limits as later calls. Recheck expiring knowledge alongside publication version. The first prompt is bounded to 8192 extra JSON bytes and leaves at least two tool slots for follow-ups when available. AgenticSearch pages ranked matches or orders the full eligible fixed-price scope in SQL. AgenticKnowledge pages policy entries and body text. Offsets apply to unchanged arguments within a current publication. After byte bounding, AgenticTurn emits scan_complete and all_returned for ranked pages. A policy continuation keeps the same scope, query and entry offset for body reads. PreviewDiagnostics allowlists coverage, scope kind and the outcome of each server calculation. The Owner sees the last calculation status independently of the unverified answer.

PublishedVocabulary matches normalized labels and variant values from current authorized details. Explicit field omissions can be filled from retained references. Gaps and question counts inform the Owner review indicator. Punctuation is an estimate and cannot establish semantic completeness. Variant-specific reads can require a model query to avoid selecting the wrong page.

Operations · PreviewOperations counts committed traced Test Chat results after acceptance, excluding suppressed turns. Only fixed numeric totals go to a Redis hash per Bangladesh day for three days. Errors from the metrics store do not trigger another send. Platform Admin reads these totals on the LLM controls page. The figures omit interrupted jobs and are operational samples. The spend ledger remains authoritative. Owner knowledge gaps remain shop-scoped in Knowledge Intake. Free-form unknowns stay out of aggregate records.

TurnTrace measures serialized message bytes at each attempted round, excluding tool definitions and transport framing. Settled spend is present only when every recorded attempt has a settlement. A missing charge hides the verified-unit average. A source field or a quote is one unit for this proxy. Use tools/agent/universal-scorecard.cjs on independently graded observations for actual cost per resolved need.

Local provider selection · scripts/provider-slot.cjs resolves an allowlisted name to a single private file. Only live mode uses a named profile. The original default is unchanged. Server-side active profile controls retain precedence. Offline tests use a scripted provider and no private credentials. See the [live scenario plan](universal-live-scenarios.md) for future limits.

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
| Assistant | app/services/plugent/assistant/ | Runtime, tools, provider adapter, spend controls and scoped replay |
| Execution | app/jobs/plugent/preview_turn_job.rb | Worker claims, replay, suppression and accepted response |
| Search | app/services/plugent/assistant/tools/ and app/services/plugent/search_index.rb | Exact, keyword, spelling and meaning match inside the catalogue and knowledge tools, and the meaning index |
| Platform | app/controllers/super_admin/plugent_llm_controls_controller.rb | Separate platform-level controls and today's prompt cache hits |
| Persistence | db/migrate/, db/schema.rb, db/plugent/ and config/initializers/monkey_patches/schema_dumper.rb | Existing database upgrades and reproducible fresh loads |

Delivery areas use config/plugent_delivery_zones.json. The pilot list is intentionally partial. Require an exact normalized, qualified match. Clarify ambiguous or unmapped locations. Bind quotes to the intended item, variant, quantity, destination and current revision. A size-only variant can inherit a verified product colour when no published variant for the item has a colour option.

The assistant can discover published categories and custom field keys with `list_catalogue_overview`. Structured search can require exact option values, price and stock on a single variant row. Discovery results require detail reads or a quote to support buyer-facing claims.

## Current engineering boundary

### B09 publication

The original seller tables hold edits. The five `plugent.live_*` tables hold the last approved snapshot. AssistantContext selects snapshot models through Plugent::Facts. A restrictive database policy blocks assistant reads of draft tables. Public response builders select fields separately from Owner warnings and draft data. Snapshot rows are internal records, never model input or API payloads in their entirety.

`PublicationChange` signs the actor, shop, versions and both preview projections. The API recomputes the review under a shared transaction lock and returns HTTP 409 for stale confirmations. A successful POST queues one request per shop. The dedicated publisher checks active Owner membership, a five-minute expiry and the expected version under an exclusive lock before replacing the snapshot in one transaction. The SQL function trusts a request submitted by the authenticated application. It does not independently verify the HTTP signature. Protect the runtime database credentials and the application authentication boundary.

Source triggers advance the revision for imports, bulk edits and deletes. Hiding or withdrawing data can invalidate the live copy immediately. Test Chat captures the version before generation, checks evidence again under a shared lock through Redis acceptance, and rechecks on replay. Live AI and photo matching remain disabled locally.

The Compose publisher receives only a restricted database login. Only that role and the database owner can consume requests locally. For other deployments provision an equivalent separate identity with schema usage and execute on `plugent.consume_publication()`. Keep the migrator out of web, worker and publisher services. After upgrading, run the full startup command and have each Owner publish the initial draft.

Owner is an account administrator. Platform Admin uses the separate SuperAdmin area. Existing agent rows remain in storage for compatibility. The transition removes Plugent catalogue access and invitation controls for those roles. Shared inbox internals still need a separate compatibility test. Never treat a platform login alone as a shop membership.

The local Compose network blocks outbound application traffic. Test Chat rejects images. The standalone historical encoder source is outside the local stack. Messenger is disconnected from this preview. No customer launch or live-provider result is implied.

[Roadmap](ROADMAP.md) · [Local run](../README.md)

## Search and prompt caching

`search_catalogue` and `search_shop_knowledge` rank exact SKUs, then keyword matches, then close spellings (`pg_trgm`), then meaning matches, merged by reciprocal rank. Results stay candidates. Claims still need product details, a knowledge reference or `calculate_quote`.

Meaning match uses the optional encoder in `docker/plugent-text/` (multilingual-e5-small, 384 dimensions) through `Plugent::Assistant::TextEncoder`. It is off unless `PLUGENT_TEXT_ENCODER_URL` is set. The launcher adds the encoder and sets it when the private `local.json` names a model volume in `textModelVolume`. `Plugent::SearchIndex` embeds published public text into `plugent.search_embeddings`, keyed by shop, record, revision, model and content digest. That table is outside the publication-version trigger. Search joins the live row on ID and revision and rechecks the digest, so an old vector never matches changed text. A meaning match needs a similarity of at least 0.83. Owner writes queue a debounced index job, and a reconcile job runs every ten minutes. The index job writes under the `indexer` runtime role. The assistant role only reads vectors.

Each search records how its rows matched as counts in the trace, without text. Test Chat shows them. **What can Plugent answer?** shows whether meaning search is off, waiting or up to date.

Prompts keep a stable prefix for provider caching: fixed rules, shop settings, history, a per-turn system message, then the buyer message. The Agentic tool contracts remain stable across lookups. Answers and tool results are never cached across turns. Adapters report the provider's cached prompt tokens, and Test Chat shows them. The ledger reserves at the full input rate and settles cached tokens at the profile's optional cached rate. Platform Admin sees today's platform cache-hit percentage and never reads a shop's ledger rows.

## Storage and permissions

PostgreSQL stores shop settings, catalogue items, variants, images and knowledge under the plugent schema. Membership comes from account_users. Web and jobs use gate1_runtime. Setup uses gate1_migrator. Recover PostgreSQL and upload storage together. Redis holds queued jobs and short-lived preview state.

Inbox setup adds the signed-in Owner without replacing old members. New inbox memberships require a shop administrator. Team records remain readable for existing conversations. Team management routes, staff selectors and assignment settings are retired. Platform provisioning requires an explicit administrator role.

The [Phase 1 catalogue contract](catalogue-agentic-plan.md) uses ShopField storage keys, CatalogueFields::MAX_DETAILS and existing snapshot permissions. CatalogueImport binds reviewed ImportUpdates to product and option revisions. CatalogueSearchQuery filters projected dynamic text before its lexical candidate cap. DetailPage returns selected fields and continuation offsets bound to the published revision. Provider calls still use ToolRegistry and publication checks.

The Owner catalogue requests workspace=true. CatalogueController pages the draft list with projected fields, labels and publication status. The browser filters across loaded pages. Product edits use the current revision and server detail limit. PublishedShopData.published_item reads the separately scoped snapshot for the product preview. CatalogueImport.vue saves approved definitions before staging rows and sends reviewed selections on confirmation.

usePlugentLocale synchronizes the selected language for mounted Plugent views. The sidebar reads it only on Plugent routes. Catalogue errors resolve from API codes using the current locale. The locale spec checks message coverage and placeholders.

AgenticSearch resolves published option labels and keys before retrieval. It reuses one query vector and read scope for a single category retry. AgenticDelivery exposes applicable configured zone fees. AgenticQuote derives conditional totals only when offer and delivery policy checks permit them. PreviewDiagnostics carries a numeric provider wait interval to the Owner screen.
