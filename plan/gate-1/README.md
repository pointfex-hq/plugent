# Reproduce Plugent Gate 1 locally

**Requirements baseline:** [Plugent Main SRS by Team Pointfex](<../Plugent Main SRS by Team Pointfex.md>). Check in-scope SRS IDs and acceptance evidence before marking a phase, MVP or handoff complete.

Use the shared review branch when available. Build from its checked-in `PlugentBrain` tree and record the full Git commit and resulting image ID. The documented run uses Docker Desktop on Windows with its image disk on D:. On another PC, substitute that machine's paths. Use a quiet host with available disk for native gem compilation and frontend assets. Use Docker Compose with support for the `!reset` override.

## Pre-build checklist

Run these checks before building on Windows. Record the result for each item and resolve any failure before retrying.

| Check | How to check | What to do if it fails |
| --- | --- | --- |
| Docker engine and Compose | Run `docker version`, `docker compose version`, and `docker info --format '{{.OSType}} {{.Architecture}}'`. Confirm the server responds and reports Linux. The verified run used Linux amd64. | Start Docker Desktop and wait for the engine. If it still times out, check whether a restart would interrupt other active containers. If Compose rejects `!reset`, update Compose and rerun the check. |
| RAM | Check available memory in Task Manager and Docker's memory view. `docker info --format '{{.MemTotal}}'` reports the engine's total allocation in bytes. | If the build is killed or Docker stops responding during native compilation, close unused apps or workloads you own and check the WSL or Docker memory limit. Keep the Dockerfile's existing low compiler parallelism. |
| Disk | Find Docker Desktop's disk image location in its settings. Run `Get-PSDrive -PSProvider FileSystem` and check free space on that drive and on the checkout drive. | If space runs low, free or move files you own, or move Docker's disk image using Docker Desktop settings. Ask before removing shared images, volumes, or build caches. |
| Loopback ports | Run `Get-NetTCPConnection -State Listen -LocalPort 3310,3812 -ErrorAction SilentlyContinue` and check `docker ps` for published ports. | Stop your own previous sandbox or choose unused ports in `GATE1_WEB_PORT` and `GATE1_MAIL_PORT` in the private env file. Use the new ports for the browser, Mailpit, and health checks. |

If the build fails, record the exact commit, failing build step and first error. A registry timeout calls for checking access to the base-image and package registries, then rerunning the same build to reuse completed layers. If the image builds but localhost fails, run `docker compose @c ps` and `docker compose @c logs --tail 80 rails loopback mailpit` using the Compose arguments below. Check Rails readiness and confirm the loopback override is loaded. Keep the internal network and browser egress restrictions in place. Redact credentials and confirmation or reset links before sharing logs.

## Setup

From the repository root in PowerShell, choose a new Compose project and keep its state directory outside the checkout. Restrict access to the state directory before generating the sandbox credentials. The commands below use cryptographically random local test credentials.

```powershell
$state = 'D:/Temp/plugent-team-gate1'
New-Item -ItemType Directory -Force $state | Out-Null
$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
icacls $state /inheritance:r /grant:r ("*$($sid):(OI)(CI)F") | Out-Null
if ($LASTEXITCODE) { throw 'State directory permissions failed' }
$envFile = Join-Path $state 'compose.env'
if (!(Test-Path $envFile)) {
  $entries = foreach ($key in 'SECRET_KEY_BASE','MIGRATOR_PASSWORD','RUNTIME_PASSWORD','REDIS_PASSWORD') {
    $bytes = New-Object byte[] 32
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    "GATE1_$key=" + [BitConverter]::ToString($bytes).Replace('-','')
  }
  $entries + @('GATE1_SOURCE_IMAGE=plugentbrain:gate1','GATE1_WEB_PORT=3310','GATE1_MAIL_PORT=3812') |
    Set-Content -Encoding ascii $envFile
}
$revision = git rev-parse HEAD
docker build --build-arg "PLUGENT_REVISION=$revision" -f PlugentBrain/docker/Dockerfile -t plugentbrain:gate1 PlugentBrain
if ($LASTEXITCODE) { throw 'Image build failed' }
docker image inspect plugentbrain:gate1 --format '{{.Id}}'

$c = @('-p','plugent-team-gate1','--env-file',$envFile,
  '-f','plan/gate-1/compose.yaml','-f','plan/gate-1/source-repro.override.yaml',
  '-f','plan/gate-1/loopback.override.yaml')
docker compose @c up --pull never -d --wait postgres redis mailpit
if ($LASTEXITCODE) { throw 'Dependency startup failed' }
docker compose @c run --pull never --rm migrate
if ($LASTEXITCODE) { throw 'Migration failed' }
docker compose @c exec -T postgres psql -X -U gate1_migrator -d plugent_gate1 -f /gate1/restricted-runtime.sql
if ($LASTEXITCODE) { throw 'Runtime role setup failed' }
docker compose @c up --pull never -d rails sidekiq loopback
if ($LASTEXITCODE) { throw 'Application startup failed' }
```

Preload the PostgreSQL/pgvector, Redis and Mailpit images by their digests in `compose.yaml` if missing. Build dependencies come from the base image and package registries. Asset compilation is network-disabled. Keep the internal application network and fixed-target loopback relay. The historical source recreation script is for the old upstream release. The walkthrough above is for PlugentBrain.

## Walkthrough and evidence

1. Wait for `http://localhost:3310/health` to return 200. Use a disposable browser profile configured to block non-loopback requests before opening the app. Record attempted external hosts and the block result. Open installation onboarding, confirm Plugent branding, and create the local test administrator.
2. Enable signup temporarily in the sandbox's persisted installation configuration. Create and confirm two synthetic Owners through Mailpit at `http://localhost:3812`, and reach their separate dashboards. Verify unauthenticated or unconfirmed access is denied. Verify reset and invalidation of old credentials and sessions. Restore signup to false after tests.
3. Create a test Inbox and conversation per account. Record own-account access and cross-account denial in both directions. Verify Rails and Sidekiq sessions use `gate1_runtime`. Verify RLS against a disposable probe with absent, own and foreign tenant context and denied foreign writes. Drop or roll back the probe. Test worker deletion with a separate disposable account and verify its two display sequences are removed.
4. Record the reviewer, date/time, exact commit and image ID, browser result, safe statuses and failures in the [evidence report](GO-NO-GO.md). Keep sign-in credentials, API tokens and confirmation/reset links private. One successful independent clean run is sufficient for the lead to record Gate 1 Go. Record Phase 1 contract decisions separately in the [review packet](API-DB-SIGNOFF.md).

Use a unique project name and fresh volumes for an independent clean run. To stop your sandbox and preserve its fixtures, use `docker compose @c stop`.
