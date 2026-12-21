\set ON_ERROR_STOP on
SELECT current_database() = 'plugent_gate1' AND current_user = 'gate1_migrator' AS sandbox \gset
\if :sandbox
GRANT USAGE ON SCHEMA plugent TO gate1_runtime;
GRANT SELECT, INSERT, UPDATE ON TABLE plugent.catalogue_items TO gate1_runtime;
GRANT USAGE ON SEQUENCE plugent.catalogue_items_id_seq TO gate1_runtime;
GRANT SELECT, INSERT, UPDATE ON plugent.setup_profiles, plugent.business_settings, plugent.knowledge_entries TO gate1_runtime;
GRANT USAGE ON SEQUENCE plugent.setup_profiles_id_seq, plugent.business_settings_id_seq, plugent.knowledge_entries_id_seq TO gate1_runtime;
GRANT SELECT, INSERT, UPDATE ON plugent.import_previews TO gate1_runtime;
GRANT SELECT, INSERT, UPDATE, DELETE ON plugent.catalogue_variants TO gate1_runtime;
GRANT USAGE ON SEQUENCE plugent.catalogue_variants_id_seq TO gate1_runtime;
GRANT SELECT, INSERT, DELETE ON plugent.catalogue_images TO gate1_runtime;
GRANT UPDATE (photo_embedding, photo_embedding_version, photo_embedding_digest, updated_at) ON plugent.catalogue_images TO gate1_runtime;
GRANT SELECT, INSERT, UPDATE ON plugent.llm_attempt_ledgers, plugent.llm_budget_windows, plugent.llm_platform_budgets, plugent.llm_runtime_controls, plugent.llm_control_audits TO gate1_runtime;
GRANT USAGE ON SEQUENCE plugent.llm_attempt_ledgers_id_seq, plugent.llm_budget_windows_id_seq, plugent.llm_platform_budgets_id_seq, plugent.llm_runtime_controls_id_seq, plugent.llm_control_audits_id_seq TO gate1_runtime;
GRANT EXECUTE ON FUNCTION plugent.trim_expired_imports() TO gate1_runtime;
GRANT SELECT, INSERT, UPDATE ON plugent.knowledge_gaps TO gate1_runtime;
GRANT USAGE ON SEQUENCE plugent.knowledge_gaps_id_seq TO gate1_runtime;
GRANT SELECT, INSERT, UPDATE ON plugent.item_field_values, plugent.variant_identities, plugent.shop_fields TO gate1_runtime;
REVOKE INSERT, UPDATE ON plugent.publication_versions FROM gate1_runtime;
GRANT SELECT ON plugent.publication_versions, plugent.live_catalogue_items, plugent.live_catalogue_variants, plugent.live_business_settings, plugent.live_shop_fields, plugent.live_knowledge_entries TO gate1_runtime;
GRANT INSERT (account_id, actor_id, expected) ON plugent.publication_requests TO gate1_runtime;
GRANT USAGE ON SEQUENCE plugent.item_field_values_id_seq, plugent.variant_identities_id_seq, plugent.shop_fields_id_seq TO gate1_runtime;
GRANT SELECT, INSERT ON plugent.preview_transcript_turns TO gate1_runtime;
GRANT USAGE ON SEQUENCE plugent.preview_transcript_turns_id_seq TO gate1_runtime;
GRANT SELECT, INSERT, UPDATE, DELETE ON plugent.search_embeddings TO gate1_runtime;
GRANT USAGE ON SEQUENCE plugent.search_embeddings_id_seq TO gate1_runtime;
\else
\echo This script is for the isolated Phase 1 database.
\quit 2
\endif
