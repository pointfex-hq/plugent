# Run Plugent locally

1. Check out the candidate named by A and record `git rev-parse HEAD`. Use Git, PowerShell, Docker Desktop in Linux mode and current Compose with `!reset`. Check RAM, Docker disk and loopback ports. [Preflight](../../plan/gate-1/README.md#pre-build-checklist)
2. Follow the [clean Compose setup](../../plan/gate-1/README.md#setup) from the repository root. On Windows put the private sandbox state and Docker disk on D: if available. Append `-f plan/gate-1/phase1-local.override.yaml` to the base overrides before Phase 1 startup. Set `PLUGENT_REVISION` from Git. [Phase 1 setup](../../plan/evidence/phase1-progress.md#reproduce-the-local-setup)
3. Keep private environment files outside Git. Setup variable names are `GATE1_SECRET_KEY_BASE`, `GATE1_MIGRATOR_PASSWORD`, `GATE1_RUNTIME_PASSWORD`, `GATE1_REDIS_PASSWORD`, `GATE1_SOURCE_IMAGE`, `GATE1_WEB_PORT` and `GATE1_MAIL_PORT`. The optional provider uses `GEMINI_API_KEY` and `PLUGENT_GEMINI_MODEL`. Template-only replies need no provider key. [Compose](../../plan/gate-1/compose.yaml), [adapter](../../PlugentBrain/app/services/plugent/assistant/gemini.rb)
4. With the `$c` arguments from the setup guide, run the commands below. Seed the two demo shops through signup and Mailpit, using fictional identities. Give both shops a visible product with the same SKU but different prices. Use the private synthetic login information only on your PC. [Browser walkthrough](../../plan/gate-1/README.md#walkthrough-and-evidence)

```powershell
docker compose @c up --pull never -d --wait postgres redis mailpit
docker compose @c run --pull never --rm migrate
docker compose @c exec -T postgres psql -X -U gate1_migrator -d plugent_gate1 -f /gate1/restricted-runtime.sql
Get-Content -Raw plan/gate-1/phase1-runtime.sql |
  docker compose @c exec -T postgres psql -X -v ON_ERROR_STOP=1 -U gate1_migrator -d plugent_gate1 -f -
docker compose @c up --pull never -d rails sidekiq loopback
docker compose @c ps
docker compose @c logs --tail 80 rails sidekiq
```

## Ordinary text review

Use a separate synthetic database and Redis instance with the restricted runtime grants. Seed two fictional Owners and a Staff member as required by the [probe](../../PlugentBrain/script/plugent_p203_probe.rb). Run from the repository root with `$runner` set to your isolated Rails container name. Use a scratch directory outside the repository, with provider credentials cleared.

This command exports only the 152 ordinary rows of the v2 evaluation fixture. Keep the reserved 48-case holdout and historical locked and holdout results out of the implementation and rerun.

```powershell
$fixture = Join-Path ([System.IO.Path]::GetTempPath()) "plugent-ordinary-$([guid]::NewGuid()).json"
$rows = @((Get-Content -Raw -Encoding utf8 docs/P2-01_TEST_CHAT_EVAL_V2.json |
  ConvertFrom-Json).cases | Where-Object split -eq 'eval')
if ($rows.Count -ne 152) { throw "Expected 152 ordinary rows" }
@{ cases = $rows } | ConvertTo-Json -Depth 20 -Compress | Set-Content -Encoding utf8NoBOM $fixture
docker cp $fixture "${runner}:/tmp/plugent-ordinary.json"
if ($LASTEXITCODE) { throw "Copy to review runner failed" }

$output = Get-Content -Raw -Encoding utf8 PlugentBrain/script/plugent_p203_review.rb |
  docker exec -i -e POSTGRES_DATABASE=plugent_p202_probe -e P203_RUN=review -e P203_REVIEW_FILE=/tmp/plugent-ordinary.json -e GEMINI_API_KEY= -e PLUGENT_GEMINI_MODEL= $runner bundle exec rails runner -
if ($LASTEXITCODE) { throw "Ordinary text runner failed" }
$results = @($output | Where-Object { $_ -match '^\{"id":' } | ForEach-Object { $_ | ConvertFrom-Json })
$failures = @($results | Where-Object { -not $_.pass -or $_.critical -or $_.metrics.call_count -ne 0 })
$failures | Select-Object id, pass, reason, critical
if ($results.Count -ne 152 -or $failures.Count) { throw "Expected 152 passes, zero critical flags and zero model calls" }
```

Run the focused Rails probe after scoring the ordinary cases or in a separate scratch database. The probe seeds additional products.

```powershell
Get-Content -Raw -Encoding utf8 PlugentBrain/script/plugent_p203_probe.rb |
  docker exec -i -e POSTGRES_DATABASE=plugent_p202_probe -e GEMINI_API_KEY= -e PLUGENT_GEMINI_MODEL= $runner bundle exec rails runner -
if ($LASTEXITCODE) { throw "Rails probe failed" }
```

The runner can exit zero with mismatches, so check the emitted rows. Use the [browser guide](TEST_CHAT.md) for desktop, 360 px, roles and shop isolation. From `PlugentBrain` run `bundle exec rspec spec/services/plugent/assistant` and `pnpm exec vitest run app/javascript/dashboard/routes/dashboard/plugent/Catalogue.spec.js` for focused suites. Keep results in the [team evidence](STATUS.md#evidence-and-what-remains).

Sanitize logs before sharing. Evidence lives in [Phase 1 progress](../../plan/evidence/phase1-progress.md), [Gate 1 Go/No-Go](../../plan/gate-1/GO-NO-GO.md) and [P2-03 results](../P2-03_FOLLOWUP_REVIEW.md).

For the 12 phone and abuse additions, copy the [fixture](../P2-03_REVIEW_ADDITIONS.jsonl) into the isolated runner and pass its path as "P203_ADDITIONS_FILE" and set "P203_RUN" to "review_additions". For the Owner preview walkthrough, use the [Test Chat setup and browser script](TEST_CHAT.md).
