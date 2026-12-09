# Run Plugent locally

1. Check out the candidate named by A and record `git rev-parse HEAD`. Use Git, PowerShell, Docker Desktop in Linux mode and current Compose with `!reset`. Check RAM, Docker disk and loopback ports. [Preflight](../../plan/gate-1/README.md#pre-build-checklist)
2. Follow the [clean Compose setup](../../plan/gate-1/README.md#setup) from the repository root. On Windows put the private sandbox state and Docker disk on D: if available. Append `-f plan/gate-1/phase1-local.override.yaml` to the base overrides before Phase 1 startup. Set `PLUGENT_REVISION` from Git. [Phase 1 setup](../../plan/evidence/phase1-progress.md#reproduce-the-local-setup)
3. Keep private environment files outside Git. Setup variable names are `GATE1_SECRET_KEY_BASE`, `GATE1_MIGRATOR_PASSWORD`, `GATE1_RUNTIME_PASSWORD`, `GATE1_REDIS_PASSWORD`, `GATE1_SOURCE_IMAGE`, `GATE1_WEB_PORT` and `GATE1_MAIL_PORT`. The optional provider uses `GEMINI_API_KEY` and `PLUGENT_GEMINI_MODEL`. Template-only replies need no provider key. [Compose](../../plan/gate-1/compose.yaml), [adapter](../../PlugentBrain/app/services/plugent/assistant/gemini.rb)
4. With the `$c` arguments from the setup guide, run the commands below. Seed the two demo shops through signup and Mailpit, using fictional identities. Give both shops a visible product with the same SKU but different prices. Use the private synthetic login information only on your PC. [Browser walkthrough](../../plan/gate-1/README.md#walkthrough-and-evidence)

```powershell
docker compose @c up --pull never -d --wait postgres redis mailpit
docker compose @c run --pull never --rm migrate
docker compose @c exec -T postgres psql -X -U gate1_migrator -d plugent_gate1 -f /gate1/restricted-runtime.sql
docker compose @c exec -T postgres psql -X -U gate1_migrator -d plugent_gate1 -f /gate1/phase1-runtime.sql
docker compose @c up --pull never -d rails sidekiq loopback
docker compose @c ps
docker compose @c logs --tail 80 rails sidekiq
```

Use a separate synthetic database and Redis index for Rails probes. Apply the same migrations and runtime grants, then create the two fixture owners and a Staff member before running the probes. The review and focused scripts guard the scratch database name and expect the synthetic native accounts/users described in the scripts. Copy the frozen v2 review fixture into the isolated runner and set `P203_REVIEW_FILE` to its container path. With that runner named by `$runner`, use the commands below. Keep the original holdout frozen. [Probe](../../PlugentBrain/script/plugent_p203_probe.rb), [review runner](../../PlugentBrain/script/plugent_p203_review.rb)

```powershell
Get-Content -Raw -Encoding UTF8 PlugentBrain/script/plugent_p203_probe.rb | docker exec -i -e POSTGRES_DATABASE=plugent_p202_probe $runner bundle exec rails runner -
Get-Content -Raw -Encoding UTF8 PlugentBrain/script/plugent_p203_review.rb | docker exec -i -e POSTGRES_DATABASE=plugent_p202_probe -e P203_REVIEW_FILE $runner bundle exec rails runner -
```

Sanitize logs before sharing. Evidence lives in [Phase 1 progress](../../plan/evidence/phase1-progress.md), [Gate 1 Go/No-Go](../../plan/gate-1/GO-NO-GO.md) and [P2-03 results](../P2-03_FOLLOWUP_REVIEW.md).

For the 12 phone and abuse additions, copy the [fixture](../P2-03_REVIEW_ADDITIONS.jsonl) into the isolated runner and pass its path as "P203_ADDITIONS_FILE" and set "P203_RUN" to "review_additions". For the Owner preview walkthrough, use the [Test Chat setup and browser script](TEST_CHAT.md).
