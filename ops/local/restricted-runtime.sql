\set ON_ERROR_STOP on
SELECT current_database() = 'plugent_gate1' AND current_user = 'gate1_migrator' AS sandbox \gset
\if :sandbox
\else
  \echo Stop: this file is only for the fresh Gate 1 database and its migrator.
  \quit 2
\endif

\getenv runtime_password GATE1_RUNTIME_PASSWORD
BEGIN;
SELECT format('CREATE ROLE gate1_runtime LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS PASSWORD %L', :'runtime_password')
WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'gate1_runtime')
\gexec
GRANT CONNECT ON DATABASE plugent_gate1 TO gate1_runtime;
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
-- Native Chatwoot creates account display sequences in its own public schema.
-- Keep probe RLS tables in a separate schema that runtime cannot own or create in.
GRANT USAGE, CREATE ON SCHEMA public TO gate1_runtime;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO gate1_runtime;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO gate1_runtime;
CREATE SCHEMA IF NOT EXISTS gate1_probe;
REVOKE ALL ON SCHEMA gate1_probe FROM PUBLIC;
GRANT USAGE ON SCHEMA gate1_probe TO gate1_runtime;
COMMIT;

SELECT current_user AS setup_actor, rolname, rolsuper, rolcreaterole, rolcreatedb, rolbypassrls
FROM pg_roles WHERE rolname = 'gate1_runtime';
