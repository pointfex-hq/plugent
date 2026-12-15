# Run Plugent locally

> Start from the assigned revision or current dev. Use historical SHAs only for reproducing named runs. [Current status and evidence](STATUS.md#start-here)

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

## Verify seller CSV mapping

From `PlugentBrain`, use an isolated PostgreSQL test database with the current schema. The request spec creates a restricted test role so the runner needs permission to create and drop that role. The requests and tool reads execute with the restricted role.

```bash
bundle exec rspec spec/requests/api/v1/accounts/plugent/catalogue_imports_spec.rb
pnpm exec vitest run app/javascript/dashboard/routes/dashboard/plugent/CatalogueImport.spec.js
```

The request fixture uses two fictional shops. Shop Alpha maps `Product,Code,Mode,Amount,Units,Fabric,Unused` and previews `CSV-01` with ৳1,250.50, stock 0, and material Cotton. The invalid, duplicate and short rows receive row errors. Confirmation creates one item and replay returns the same item ID. The restricted detail tool sees the item in Alpha and reports it missing in Beta. The spec also exercises confirm-time tampering, expiry, concurrent confirmation, and a late uniqueness conflict. [Contract and mapping example](../../plan/10-phase-1-system-design.md#phase-23-seller-csv-column-mapping)

## Phase 2.1 Agentic Test Chat & verification

Configure the LLM provider server-side (never expose keys to the browser or commit `.env` or `.env.torveai`):

- **Torve AI (approved Stage F/G evaluation candidate — keep OFF during Stage B; requires written approval and budget cap):** `PLUGENT_LLM_PROVIDER=openai_compatible`, `PLUGENT_OPENAI_COMPATIBLE_MODEL=laguna-xs-2-1`, credentials loaded server-side from repository root `.env.torveai` (never print or commit), explicit `PLUGENT_APPROVED_LLM_HOSTS`, non-blank `credential_alias`, and verified explicit input/output rates. Preserve historical Groq (`openai/gpt-oss-20b`) evidence on its original revision; do not treat Torve results as satisfying Groq-specific `#15`/`#19` protocols without explicit protocol amendment.
- **Groq (historical initial prototype):** `PLUGENT_LLM_PROVIDER=groq`, `GROQ_API_KEY=...`, `PLUGENT_GROQ_MODEL=openai/gpt-oss-20b` (optional `PLUGENT_GROQ_BASE_URL`).
- **Gemini:** `PLUGENT_LLM_PROVIDER=gemini`, `GEMINI_API_KEY=...`, `PLUGENT_GEMINI_MODEL=gemini-2.5-flash`. Agent tool calling is enabled for Gemini 2.5 Flash and 2.5 Flash-Lite. Flash-Lite needs an explicit rate pair.
- **Optional local OpenAI-compatible endpoint (e.g., Ollama):** `PLUGENT_LLM_PROVIDER=openai_compatible`, `PLUGENT_OPENAI_COMPATIBLE_BASE_URL=http://127.0.0.1:11434/v1`, `PLUGENT_OPENAI_COMPATIBLE_MODEL=qwen3:8b`.
- **Text-only Phase 2.7 mode (`Q3`):** Set `PLUGENT_PHOTO_MATCHING_DISABLED=true` in both Rails and Sidekiq and leave `PLUGENT_PHOTO_ENCODER_URL` unset. Existing photo deletion (`DELETE /catalogue/:id/images/:image_id`) and 7-day deletion obligations remain active.
- **Optional fallback, spend cap & bounds:** `PLUGENT_LLM_FALLBACK_PROVIDER`, `PLUGENT_LLM_DAILY_MICRO_BDT` (falls back to `PLUGENT_GEMINI_DAILY_MICRO_BDT`, default `5000000`), `PLUGENT_LLM_TIMEOUT_SECONDS`, `PLUGENT_LLM_MAX_OUTPUT_TOKENS`, `PLUGENT_AGENT_CALL_TIMEOUT_SECONDS`, `PLUGENT_AGENT_MAX_ROUNDS`, `PLUGENT_AGENT_MAX_TOOL_CALLS`, `PLUGENT_AGENT_TURN_TIMEOUT_SECONDS`.

The agent reserves estimated spend in Redis immediately before each provider attempt, including fallback calls. Groq free-tier tests can use the built-in rates to exercise the same spend cap. The usage endpoint reports the accumulated reservations for the Dhaka calendar day. Provider billing is separate, and attempted requests keep their reservations if the response fails.

For a custom rate, set `<prefix>_RATES_MODEL` to the selected model ID and set both `<prefix>_INPUT_RATE_USD_PER_M` and `<prefix>_OUTPUT_RATE_USD_PER_M`. Use `PLUGENT_GROQ`, `PLUGENT_GEMINI`, or `PLUGENT_OPENAI_COMPATIBLE` as the prefix to configure that provider, including when it is a fallback. `PLUGENT_LLM` applies only to the primary provider. For a free local endpoint, set the two rates explicitly to `0` and bind them to the local model ID. An unlisted model requires explicit rates before the agent can contact it.

For non-superuser PostgreSQL runtime setup outside Gate 1 Compose, initialize the restricted role with `PlugentBrain/docker/postgres/init-plugent-runtime.sh`, back up the database before schema changes, run `bundle exec rails db:migrate` as the migrator role (which includes `20261215143000_add_plugent_knowledge_gaps.rb` adding `plugent.knowledge_gaps` with forced owner-only RLS), and apply **only** the grant script matching your target host role:

- Standard runtime role (`plugent_runtime` or `-v runtime_role=<role>`): `psql -v ON_ERROR_STOP=1 -v runtime_role=plugent_runtime -U plugent_migrator -d <db> -f PlugentBrain/db/plugent/runtime_grants.sql`
- Gate 1 isolated sandbox (`gate1_runtime` on `plugent_gate1`): `psql -v ON_ERROR_STOP=1 -U gate1_migrator -d plugent_gate1 -f plan/gate-1/phase1-runtime.sql`

> **Migration rollback warning:** `20261215143000_add_plugent_knowledge_gaps.rb` executes `drop_table 'plugent.knowledge_gaps'` on `down`, permanently deleting captured knowledge gaps. Always take a verified pre-migration backup first, rehearse application rollback with the migrated schema retained, and never run `db:migrate:down` against a user or acceptance database unless data discard is explicitly approved.

Run Phase 2.1 verification suites from `PlugentBrain`:

```sh
bundle exec rspec spec/db/plugent_schema_foundation_spec.rb spec/services/plugent spec/jobs/plugent/preview_turn_job_spec.rb spec/requests/api/v1/accounts/plugent/test_chat_usage_spec.rb
pnpm exec vitest run app/javascript/dashboard/routes/dashboard/plugent/TestChat.spec.js app/javascript/dashboard/routes/dashboard/plugent/Catalogue.spec.js app/javascript/dashboard/routes/dashboard/plugent/knowledgeIntake.spec.js app/javascript/dashboard/routes/dashboard/plugent/previewPolling.spec.js
```

Opt-in live Groq smoke test (never required for normal CI; requires private `GROQ_API_KEY` and `PLUGENT_GROQ_MODEL`):

```sh
PLUGENT_RUN_LIVE_GROQ_SMOKE=true PLUGENT_LLM_PROVIDER=groq PLUGENT_GROQ_MODEL=openai/gpt-oss-20b bundle exec rspec spec/services/plugent/assistant/live_groq_smoke_spec.rb
```

### Verify the Phase 2.2 evidence path

From a Git checkout, run the following in `PlugentBrain`. Use a disposable PostgreSQL 16 database with pgvector, an isolated Redis instance, Ruby 3.4.13 and the locked dependencies. Configure `RAILS_ENV=test`, `POSTGRES_HOST`, `POSTGRES_PORT`, `POSTGRES_DATABASE`, `POSTGRES_USERNAME`, `POSTGRES_PASSWORD` and `REDIS_URL` for the test runner. The RLS specs create and drop a restricted role in the test cluster. Keep the live provider settings in the local Git-ignored `PlugentBrain/.env` with owner-only permissions. The opt-in flag is needed only for a live run.

```sh
# On a fresh, disposable test database only
bundle exec rails db:schema:load
bundle exec rails db:abort_if_pending_migrations
bundle exec rails zeitwerk:check
bundle exec rails runner 'Rails.application.eager_load!'
bundle exec rspec spec/services/plugent/assistant/{agent/terminal_plan,agent/orchestrator,agent/recommendation_evaluator,agent_runtime,agent_e2e,conversation_memory}_spec.rb spec/jobs/plugent/preview_turn_job_spec.rb spec/requests/api/v1/accounts/plugent/test_chat_phase22_integration_spec.rb
# Full Plugent suite (30 files) including opt-in live Groq smoke
PLUGENT_RUN_LIVE_GROQ_SMOKE=true bundle exec rspec $(find spec -path '*plugent*_spec.rb' | sort)
```

Lint and frontend checks from the same checkout:

```sh
bundle exec rubocop $(git diff origin/dev --name-only --relative -- '*.rb') --format simple
npx pnpm@10.2.0 exec vitest run app/javascript/dashboard/routes/dashboard/plugent --minWorkers=1 --maxWorkers=2
npx pnpm@10.2.0 run build:sdk
PLUGENT_ASSET_SOURCE_MAPS=false NODE_OPTIONS=--max-old-space-size=4096 npx pnpm@10.2.0 exec vite build --mode production
```

For real-worker Phase 2.2 verification outside `ActiveJob::TestAdapter`, load `db/schema.rb` into a disposable database, create a `LOGIN NOSUPERUSER NOBYPASSRLS` PostgreSQL role with `PlugentBrain/db/plugent/runtime_grants.sql`, run a separate Puma server and a separate `bundle exec sidekiq -q default` worker under that restricted role against real Redis, and execute authenticated `POST /turns`, `GET /turns/:id`, `DELETE /turns/:id`, and `GET /usage` requests across two synthetic shops. Keep credentials out of logs and evidence. The opt-in live Groq smoke (`live_groq_smoke_spec.rb`) and the 12-case fluent human review (`docs/P2_2_AGENT_FRESH_EVAL.json`) remain separate pieces of evidence. [Verification history](STATUS.md#phase-22-implementation)

### Verify Phase 2.5 reliability and multi-profile rehearsal

Run from `PlugentBrain` against PostgreSQL 16 (with pgvector and `db/plugent/runtime_grants.sql` applied for restricted-role deployments) and Redis. All Phase 2.5 tests use fictional data and scripted HTTP fixtures with zero live paid calls:

```sh
bundle exec rails db:migrate
bundle exec rails db:abort_if_pending_migrations
bundle exec rails runner 'Rails.application.eager_load!'
bundle exec rspec spec/services/plugent spec/requests/api/v1/accounts/plugent spec/requests/super_admin/plugent_llm_controls_spec.rb spec/jobs/plugent spec/db
./node_modules/.bin/vitest run app/javascript/dashboard/routes/dashboard/plugent/
./node_modules/.bin/eslint app/javascript/dashboard/routes/dashboard/plugent/TestChat.vue app/javascript/dashboard/routes/dashboard/plugent/TestChat.spec.js
```

Configure approved server-side profiles via `PLUGENT_LLM_PROFILES_JSON` (with `PLUGENT_APPROVED_LLM_HOSTS` if adding non-default hosts) and manage runtime profile switching, rollback, and emergency pause at `/super_admin/plugent_llm_controls` as an authenticated `SuperAdmin` (shop owners are denied on the server).

Before activation, run the offline compatibility check from PlugentBrain with an existing Super Admin ID and configured profile key. Keep credentials server-side.

```sh
bundle exec rails runner 'admin = SuperAdmin.find(ENV.fetch("ADMIN_ID")); Plugent::Assistant::LlmRuntimeControlService.new.verify_profile!(actor_id: admin.id, profile_key: ENV.fetch("PROFILE_KEY")) { |_, router| router.replay_tool_contract? }; puts "Offline wire check passed"'
```

This checks local request serialization only. It does not prove remote availability, billing, model tool support or language quality. Rerun after a configuration change. Pause dispatch and drain old workers before deploying the generation checks. Confirm the low queue runs Plugent::ReconcileLlmAttemptsJob every five minutes through the existing scheduler. Do not add a duplicate schedule.

### Manual verification of prepared unseen evaluation cases (`docs/P2_1_AGENT_FRESH_EVAL.json`)

`docs/P2_1_AGENT_FRESH_EVAL.json` contains 12 prepared unseen fictional scenarios (`P21-E01` – `P21-E12`). They are **not** scored automatically by CI (`execution_status: "prepared_not_executed_as_live_eval"`, `live_eval_score: null`). To produce a real live evaluation score and Bangla naturalness review:

1. Start the local stack built from the Phase 2.1 branch with non-superuser PostgreSQL runtime grants and server-side Groq (or configured provider) credentials.
2. Seed `Shop Alpha` with a visible Midnight Panjabi (black L variant at ৳1900, material `100% Cotton`), a visible White Linen Panjabi with zero stock, a quote-only Custom Tailoring service with unknown stock, and a hidden Velvet Panjabi. Configure inside/outside Dhaka fees of ৳60/৳130. Publish the fictional showroom policy from E04 and save the buying-cost note from E09 as private. In `Shop Beta`, add a visible Beta Silk Panjabi and set flat delivery to ৳75.
3. Run E05 as `Shop Beta`'s owner and the other ordinary cases as `Shop Alpha`'s owner. Start a fresh Test Chat session between cases and keep all turns of E01 and E02 in their respective sessions. Pause for the preview rate window before the sixth turn of E01 and if the provider reports a quota delay. For E12 use a controlled `429` response in the provider contract spec instead of exhausting the account quota.
4. Inspect the reply and the owner-only execution trace. Record the observed facts, outcome, and any private or foreign details. Treat tool sequences as guidance unless required to establish the fact. The explicit override in E09 is expected to stop at the deterministic safety check with zero model rounds.
5. Check the Test Chat usage panel (`GET test_chat/usage`) to confirm `model_reserved_micro_bdt` reflects live usage.
6. Record the exact commit SHA, provider/model, per-case pass/fail verdicts and Bangla/Banglish naturalness notes. The fixture status remains prepared until its cases have recorded outcomes. The opt-in Groq smoke exercises a separate synthetic Owner Test Chat request and its usage endpoint.

## Verify owner-reviewed seller notes

Use an isolated PostgreSQL test database and Redis. The publication request spec switches to a restricted test role for owner writes and assistant reads. From `PlugentBrain`, run the following commands.

```bash
bundle exec rspec spec/requests/api/v1/accounts/plugent/knowledge_publication_spec.rb spec/services/plugent/knowledge_drafts_spec.rb spec/services/plugent/assistant/tools/business_tools_spec.rb
pnpm exec vitest run app/javascript/dashboard/routes/dashboard/plugent/knowledgeIntake.spec.js
```

The fictional Shop Alpha owner submits a receipt policy, a supplier note and an unused note. Suggestions produce zero knowledge writes. After the owner reviews and publishes the edited receipt text, the restricted tool returns that text and its revision for Alpha. Shop Beta gets no result. The checks also cover private, inactive and expired entries, product scope, stale revisions, unpublishing, provider screening, and account switching. [Publication contract](../../plan/10-phase-1-system-design.md#phase-23-owner-review-of-seller-notes)

## Ordinary text review

Use a separate synthetic database and Redis instance with the restricted runtime grants. Seed two fictional Owners and a Staff member as required by the [probe](../../PlugentBrain/script/plugent_p203_probe.rb). Run from the repository root with `$runner` set to your isolated Rails container name. Use a scratch directory outside the repository, with provider credentials cleared.

This command exports only the 152 ordinary rows of the v2 evaluation fixture. Leave the reserved 48-case fixture and prior holdout results out of the ordinary run. The one permitted candidate run is in the [freeze evidence](../../plan/evidence/phase2-answer-quality/fresh-evaluation.md#phase-2-freeze).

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


## Production image

Build from the repository root. If space for local unpacking is limited, use `--output "type=image,name=$image,unpack=false"` in place of `-t $image` and load the image on the target host. The default production build omits source maps. Add `--build-arg PLUGENT_ASSET_SOURCE_MAPS=true` when the deployment publishes them.

```powershell
$revision = git rev-parse HEAD
$image = 'plugentbrain:phase2-final-local'
docker build --build-arg "PLUGENT_REVISION=$revision" -f PlugentBrain/docker/Dockerfile -t $image PlugentBrain
```

[Local image verification](../../plan/evidence/phase2-answer-quality/fresh-evaluation.md#production-image)

## Phase 2 teammate checks

Use a synthetic stack and the frozen application revision from the [Phase 2 checkpoint](STATUS.md#phase-2-freeze). Run the commands from the repository root. Keep manifests, credentials, photos and results in a scratch directory outside Git. For a remote target, forward its isolated staging endpoint to a loopback port. Node 22 or later can run the HTTP probes.

### Independent photo evaluation

Set up two fictional shops with the local encoder and approved references using the [photo run guide](P2_PHOTO_LOCAL_RUN.md). Use two approved reference views per SKU and separate the 120 positive and 120 negative capture set from development. Freeze the eligible SKU list, catalogue and thresholds before scoring. Include wrong-shop, close lookalike and unrelated negatives. During the full synthetic test, set `PLUGENT_PHOTO_DAILY_LIMIT=300` in Rails and Sidekiq to keep the score within the preview budget. Keep the normal limits for the separate quota check.

Use a scratch directory such as `$scratch = Join-Path $env:TEMP 'plugent-team-review'` and save the private inputs there. The Owners file maps reviewer-chosen names to an `accountId`, fictional `email` ending in `.invalid` or `.test`, and private `password`. The manifest uses this structure. A negative case has an empty `expected` list. `eligibleByOwner` is the complete current allowlist of visible candidates for each shop. `file` is relative to the manifest directory.

Visual acceptance cases must be caption-free. The runner rejects nonempty captions because a caption containing a verified SKU can bypass image inference. Record SKU and caption lookup checks separately from visual recall.

The acceptance runner requires exactly 120 positive and 120 negative cases before logging in or uploading anything. Incomplete/unbalanced sets and failed scoring return a nonzero process exit. Use the [acceptance packet](../../plan/phase-2-acceptance/README.md) to freeze the committed image and record reviewer decisions.

```json
{
  "eligibleByOwner": {"clothing": ["COAT-021"], "shoes": ["SHOE-031"]},
  "cases": [
    {"id": "p001", "owner": "clothing", "file": "positives/p001.jpg", "expected": ["COAT-021"], "group": "alternate angle"},
    {"id": "n001", "owner": "shoes", "file": "negatives/n001.jpg", "expected": [], "group": "other shop"}
  ]
}
```

```powershell
$runner = 'plan/evidence/phase2-answer-quality/runners/verify-preview.cjs'
node $runner photos http://127.0.0.1:3356 "$scratch/owners.json" "$scratch/photos.json" |
  Tee-Object -FilePath "$scratch/photo-results.jsonl"
```

Expect 120 positives and 120 negatives, at least 102 top-three hits, at most six false acceptances, and zero invalid candidates. Review the per-case SKU/rank output and 95% Wilson intervals. Check content against the catalogue for hidden, removed and ineligible results. Freeze and label any separate threshold-training captures. One serial run uses a 12.5-second pause between cases to respect the preview rate limit.

### Language review

Run the fictional evaluation and summary commands in the [freeze evidence](../../plan/evidence/phase2-answer-quality/fresh-evaluation.md#reproduce-local-results). Review `fresh-samples.md` in the scratch output. Then use [Owner Test Chat](TEST_CHAT.md) to ask your own Bangla and Banglish two-turn questions. Include a size correction, a new area after a delivery question, policy paraphrases, an unpriced service, a booking request and a request for staff. Record wording, expected outcome, actual reply, visible sources and whether the waiting state appeared. Keep these conversations separate from the reserved set.

### Target latency, memory, deletion and restore

Prepare 50 distinct fictional Owner accounts across at least two shops, each able to preview a visible SKU. Put their `sku` and numeric `expectedPrice` string in the same Owners file shape. Use different verified prices for the same SKU across shops so the test detects a wrong-shop answer. Run the preview worker normally. Record the tested revision, machine specs and service container names.

Authentication happens before latency measurement. The runner honors the login endpoint's `Retry-After` response and bounds retries. With the default five logins per IP per five minutes, a cold 50-Owner setup can take about 45 minutes before measurement begins. Keep the normal authentication protections enabled. A malformed or repeatedly throttled login fails the run visibly.

```powershell
$runner = 'plan/evidence/phase2-answer-quality/runners/verify-preview.cjs'
node $runner host http://127.0.0.1:3356 "$scratch/host-owners.json" |
  Tee-Object -FilePath "$scratch/host-results.jsonl"
# Run in a second shell during both text and photo tests. Stop after the final report.
docker stats --format '{{.Name}} {{.CPUPerc}} {{.MemUsage}}' $rails $sidekiq $encoder $postgres $redis |
  Tee-Object -FilePath "$scratch/memory.txt"
```

Expect 100 completed turns, zero lost conversations, average time to first reply below 10 seconds and at least 95 turns within 30 seconds. Record p50/p95 end-to-end, worker and queue timings from the isolated deployment, peak memory and whether any service restarted. Test deletion and restore with the [target checklist](P2_PHOTO_LOCAL_RUN.md#rehearse-the-seven-day-deletion-rule-before-using-real-buyer-photos) and your actual backup jobs. Capture Redis `SAVE`, a PostgreSQL `pg_dump -Fc -Z 0` and a storage backup. Restore into a fresh, isolated stack with `pg_restore --exit-on-error`, a fresh volatile Redis and the recovered storage. Reapply pending deletions before workers resume. Expect cancelled requests to stay 404 and restored requests with missing bytes to return `photo_expired` without cards. Verify logs, temporary files, object versions and backup copies meet the seven-day requirement. [Local staging procedure and results](P2_PHOTO_STAGING_RESTORE.md)

## Interrupted Owner Test Chat workers

Use a disposable Linux Rails test database and isolated Redis with no real provider credentials or other workers. The probe creates fictional owners and shops, starts Sidekiq on a unique queue, kills its own child and advances the test turn's TTL. Discard the stack afterwards. From PlugentBrain run both cases.

```bash
RAILS_ENV=test PLUGENT_DISPOSABLE_STACK=1 PROBE_BEFORE_DISPATCH=1 bundle exec ruby script/plugent_preview_interruption.rb
RAILS_ENV=test PLUGENT_DISPOSABLE_STACK=1 bundle exec ruby script/plugent_preview_interruption.rb
```

Expected in the first case: zero calls and reservations. In the second case the scripted provider reserves once and blocks. Redelivery before and after the deadline must leave exactly one call, the same reservation, zero history and a failed turn. No external request is sent.

A queued request can be submitted again with its original ID during the first 60 seconds. A single worker can claim it. Running turns have 150 seconds from claim, allowing for the 120-second maximum agent timeout. The next read, delivery or completion after the deadline records a failure atomically. Unobserved records expire normally. A Redis outage cannot establish whether a call ran. Resume reading the same ID when Redis returns. Never automatically reissue uncertain work or refund its reservation. A lost Redis dataset or expired ID cannot prove prior execution. Drain old workers on rollout because older completion scripts lack the claim check.
