\set ON_ERROR_STOP on
\getenv secret GATE1_PUBLISHER_PASSWORD
SELECT 'CREATE ROLE gate1_publisher LOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS'
WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'gate1_publisher') \gexec
ALTER ROLE gate1_publisher PASSWORD :'secret';
GRANT USAGE ON SCHEMA plugent TO gate1_publisher;
GRANT EXECUTE ON FUNCTION plugent.consume_publication() TO gate1_publisher;
REVOKE ALL ON FUNCTION plugent.consume_publication() FROM gate1_runtime;
REVOKE gate1_publisher FROM gate1_runtime;
