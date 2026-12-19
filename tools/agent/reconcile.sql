-- Test stack only, after the queues drain. Read as the migration role.
\set ON_ERROR_STOP on
BEGIN READ ONLY;
SELECT state, count(*) AS attempts, sum(reserved_micro_bdt) AS originally_reserved,
       sum(settled_micro_bdt) AS settled
FROM plugent.llm_attempt_ledgers WHERE account_id BETWEEN :first_shop AND :last_shop
GROUP BY state ORDER BY state;

DO $$
BEGIN
  IF current_database() <> 'plugent_diag' THEN RAISE EXCEPTION 'wrong database'; END IF;
  IF EXISTS (SELECT 1 FROM plugent.llm_attempt_ledgers GROUP BY account_id, turn_id, attempt_no HAVING count(*)>1)
    THEN RAISE EXCEPTION 'duplicate debit'; END IF;
  IF EXISTS (SELECT 1 FROM plugent.llm_attempt_ledgers WHERE state IN ('dispatching','reserved'))
    THEN RAISE EXCEPTION 'pending attempt'; END IF;
END $$;

WITH debits AS (
  SELECT account_id, period_date, period_month, coalesce(settled_micro_bdt,reserved_micro_bdt) AS held,
    coalesce(settled_micro_bdt,0) AS paid FROM plugent.llm_attempt_ledgers
), expected AS (
  SELECT account_id, kind, key, sum(held) AS held, sum(paid) AS paid FROM debits,
    LATERAL (VALUES ('daily',period_date::text),('monthly',period_month::text)) periods(kind,key)
  GROUP BY GROUPING SETS ((account_id,kind,key),(kind,key))
), actual AS (
  SELECT account_id,period_kind AS kind,period_key AS key,reserved_micro_bdt AS held,settled_micro_bdt AS paid
    FROM plugent.llm_budget_windows
  UNION ALL SELECT NULL,period_kind,period_key,reserved_micro_bdt,settled_micro_bdt FROM plugent.llm_platform_budgets
), differences AS (
  (SELECT * FROM expected EXCEPT SELECT * FROM actual)
  UNION ALL (SELECT * FROM actual EXCEPT SELECT * FROM expected)
)
SELECT count(*) AS differences, 1/(count(*)=0)::integer AS balanced FROM differences;
ROLLBACK;
