\set ON_ERROR_STOP on
SELECT current_database() = 'plugent_gate1' AND current_user = 'gate1_migrator' AS sandbox \gset
\if :sandbox
GRANT USAGE ON SCHEMA plugent TO gate1_runtime;
GRANT SELECT, INSERT ON TABLE plugent.catalogue_items TO gate1_runtime;
GRANT USAGE ON SEQUENCE plugent.catalogue_items_id_seq TO gate1_runtime;
GRANT SELECT, INSERT, UPDATE ON plugent.setup_profiles, plugent.business_settings, plugent.knowledge_entries TO gate1_runtime;
GRANT USAGE ON SEQUENCE plugent.setup_profiles_id_seq, plugent.business_settings_id_seq, plugent.knowledge_entries_id_seq TO gate1_runtime;
GRANT SELECT, INSERT, UPDATE ON plugent.import_previews TO gate1_runtime;
\else
\echo This script is for the isolated Phase 1 database.
\quit 2
\endif
