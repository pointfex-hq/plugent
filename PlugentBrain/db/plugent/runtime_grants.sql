-- Least-privilege plugent schema grants for a NOSUPERUSER NOBYPASSRLS runtime role.
-- Run as the migration/owner role after `rails db:migrate` or `rails db:schema:load`:
--   psql -v ON_ERROR_STOP=1 -v runtime_role=plugent_runtime -U plugent_migrator -d <db> -f db/plugent/runtime_grants.sql
\set ON_ERROR_STOP on
\if :{?runtime_role}
\else
\set runtime_role plugent_runtime
\endif

SELECT format('GRANT USAGE ON SCHEMA plugent TO %I', :'runtime_role') \gexec
SELECT format('GRANT SELECT, INSERT, UPDATE ON TABLE plugent.catalogue_items TO %I', :'runtime_role') \gexec
SELECT format('GRANT USAGE ON SEQUENCE plugent.catalogue_items_id_seq TO %I', :'runtime_role') \gexec
SELECT format('GRANT SELECT, INSERT, UPDATE ON plugent.setup_profiles, plugent.business_settings, plugent.knowledge_entries TO %I', :'runtime_role') \gexec
SELECT format('GRANT USAGE ON SEQUENCE plugent.setup_profiles_id_seq, plugent.business_settings_id_seq, plugent.knowledge_entries_id_seq TO %I', :'runtime_role') \gexec
SELECT format('GRANT SELECT, INSERT, UPDATE ON plugent.import_previews TO %I', :'runtime_role') \gexec
SELECT format('GRANT SELECT, INSERT, UPDATE, DELETE ON plugent.catalogue_variants TO %I', :'runtime_role') \gexec
SELECT format('GRANT USAGE ON SEQUENCE plugent.catalogue_variants_id_seq TO %I', :'runtime_role') \gexec
SELECT format('GRANT SELECT, INSERT, DELETE ON plugent.catalogue_images TO %I', :'runtime_role') \gexec
SELECT format('GRANT UPDATE (photo_embedding, photo_embedding_version, photo_embedding_digest, updated_at) ON plugent.catalogue_images TO %I', :'runtime_role') \gexec
SELECT format('GRANT SELECT, INSERT, UPDATE ON plugent.llm_attempt_ledgers, plugent.llm_budget_windows, plugent.llm_platform_budgets, plugent.llm_runtime_controls, plugent.llm_control_audits TO %I', :'runtime_role') \gexec
SELECT format('GRANT USAGE ON SEQUENCE plugent.llm_attempt_ledgers_id_seq, plugent.llm_budget_windows_id_seq, plugent.llm_platform_budgets_id_seq, plugent.llm_runtime_controls_id_seq, plugent.llm_control_audits_id_seq TO %I', :'runtime_role') \gexec
SELECT format('GRANT EXECUTE ON FUNCTION plugent.trim_expired_imports() TO %I', :'runtime_role') \gexec
SELECT format('GRANT SELECT, INSERT, UPDATE ON plugent.knowledge_gaps TO %I', :'runtime_role') \gexec
SELECT format('GRANT USAGE ON SEQUENCE plugent.knowledge_gaps_id_seq TO %I', :'runtime_role') \gexec
SELECT format('GRANT SELECT, INSERT, UPDATE ON plugent.item_field_values, plugent.variant_identities, plugent.shop_fields TO %I', :'runtime_role') \gexec
SELECT format('REVOKE INSERT, UPDATE ON plugent.publication_versions FROM %I', :'runtime_role') \gexec
SELECT format('GRANT SELECT ON plugent.publication_versions, plugent.live_catalogue_items, plugent.live_catalogue_variants, plugent.live_business_settings, plugent.live_shop_fields, plugent.live_knowledge_entries TO %I', :'runtime_role') \gexec
SELECT format('GRANT INSERT (account_id, actor_id, expected) ON plugent.publication_requests TO %I', :'runtime_role') \gexec
SELECT format('GRANT USAGE ON SEQUENCE plugent.item_field_values_id_seq, plugent.variant_identities_id_seq, plugent.shop_fields_id_seq TO %I', :'runtime_role') \gexec
SELECT format('GRANT SELECT, INSERT ON plugent.preview_transcript_turns TO %I', :'runtime_role') \gexec
SELECT format('GRANT USAGE ON SEQUENCE plugent.preview_transcript_turns_id_seq TO %I', :'runtime_role') \gexec
SELECT format('GRANT SELECT, INSERT, UPDATE, DELETE ON plugent.search_embeddings TO %I', :'runtime_role') \gexec
SELECT format('GRANT USAGE ON SEQUENCE plugent.search_embeddings_id_seq TO %I', :'runtime_role') \gexec
