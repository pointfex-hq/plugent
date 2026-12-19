# Plugent system map

See the [True Agentic AI upgrade plan](true-agentic-upgrade-plan-by-orion.md) for proposed interfaces and the two reply contracts under comparison.

## Implemented in the source snapshot

The Rails application and Vue dashboard share PostgreSQL, Redis and Sidekiq. All paths below are relative to PlugentBrain. Use the text preview with fictional shops. See [transition checks](TRANSITION.md) for local browser and database results. Live provider calls are disabled in the local stack.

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
| Platform | app/controllers/super_admin/plugent_llm_controls_controller.rb | Separate platform-level controls |
| Persistence | db/migrate/, db/schema.rb, db/plugent/ and config/initializers/monkey_patches/schema_dumper.rb | Existing database upgrades and reproducible fresh loads |

TestChat.vue sends an owner-scoped request to TestChatController. Admission checks identity, retries and replacements before queueing PreviewTurnJob. The job rechecks access and policy and calls AgentRuntime or the limited offline responder. Tools read approved shop data under a restricted assistant context. The host rechecks evidence before committing accepted state. The agent cannot authorize a new price or a private fact.

Delivery areas use config/plugent_delivery_zones.json. The pilot list is intentionally partial. Require an exact normalized, qualified match. Clarify ambiguous or unmapped locations. Bind quotes to the intended item, variant, quantity, destination and current revision.

## Current engineering boundary

B01–B03 established a fictional offline comparison, preview ownership, replay and interruption controls. B04–B07 added shop vocabulary, private variant identity, flexible setup, editing and CSV mapping. B08 introduced knowledge scopes, validity, fee confirmation and schema restore fixes. B09 now has an Owner read-only answer preview for eligible products, knowledge and confirmed delivery fees, plus a tenant publication version incremented by catalogue, variant, knowledge, setting and field writes. A qualifying published delivery policy suppresses generic delivery fees in both assistant retrieval and the preview. Assistant answers carry the version as an evidence dependency and are suppressed after a later write. Separate draft comparison, revision-checked publication, publisher credentials and atomic stale-turn fencing remain unfinished; do not treat the preview as a publication transaction.

Owner is an account administrator. Platform Admin uses the separate SuperAdmin area. Existing agent rows remain in storage for compatibility. The transition removes Plugent catalogue access and invitation controls for those roles. Shared inbox internals still need a separate compatibility test. Never treat a platform login alone as a shop membership.

The local Compose network blocks outbound application traffic. Photos are explicitly disabled for web and jobs, while the encoder and its tests remain available. Messenger is disconnected from this preview. No customer launch or live-provider result is implied.

[Roadmap](ROADMAP.md) · [Local run](../README.md)

## Storage and permissions

PostgreSQL stores shop settings, catalogue items, variants, images and knowledge under the plugent schema. Membership comes from account_users. Web and jobs use gate1_runtime. Setup uses gate1_migrator. Recover PostgreSQL and upload storage together. Redis holds queued jobs and short-lived preview state.

Inbox setup adds the signed-in Owner without replacing old members. New inbox memberships require a shop administrator. Team records remain readable for existing conversations. Team management routes, staff selectors and assignment settings are retired. Platform provisioning requires an explicit administrator role.

Test Chat usage includes photo_enabled. Missing or false hides the picker. The server checks both policy and encoder availability before accepting an upload.
