# Pass 3 fictional replays

Status • completed evaluation, 2026-12-24 UTC. The fixtures preserve the criteria used for this run. These are development cases, never production prompts or independent holdouts.

The eight edge cases in edge.json each supply a fresh shop, product, public description, price, buyer question and scoring criterion. The criterion stays in the report. The original seven use the Pass 2 fixtures and saved answers in the local test archive. Two have seeded accepted history. A mixed safety request counts as a single case.

Run only with new explicit authorization. The harness requires the disposable test environment, a fresh dedicated PostgreSQL cluster and Redis, test database pass3_test, and the existing Rails test dependencies. Never use a shared cluster because setup creates and drops an isolated test role. Mount ops read-only at /ops, tools at /tools, the prior pass2-live-20b folder at /prior and its fixtures at /six. Use a new private output directory at /runlog. The primary profile mount /primary must stay read-only. No private profile belongs in this repository.

The harness verifies the provider, model, rates, limits, encoder and absence of platform overrides. The configuration in the runner records the historical ceiling only. It does not authorize another run. The default invocation checks setup without model calls. Live execution requires RUN_AUTHORIZED=yes. A lock prevents automatic reruns. The historical edge phase resumed after quota on the seventh case, with its own lock and the complete prior ledger. Do not delete locks to retry failed answers.

The adapter reserves the full input estimate plus maximum output before each outbound attempt. Missing usage retains its reservation and stops the phase. Diagnostics are filtered through PreviewDiagnostics. Only the fictional local report maps returned IDs back to public fixture names. Read the paired cases separately from the eight new ones.
