# Gate 1 local Compose runbook

Use an authorized Docker host with Compose and available local ports. The file pins the upstream CE image plus PostgreSQL, Redis and Mailpit. This is a disposable sandbox. Mail goes to its local Mailpit only. Database is bound to loopback for verification; Redis has no host port. Never point this configuration at an existing database.

Run `bash bootstrap.sh` from this directory on the Docker host. It uses your normal Docker access or asks for sudo in the invoking terminal. It preserves sandbox secrets in a private user state file.

For a manual sequence, create a private environment file outside the checkout:

```sh
gate1_env=$(mktemp)
chmod 600 "$gate1_env"
for key in SECRET_KEY_BASE MIGRATOR_PASSWORD RUNTIME_PASSWORD REDIS_PASSWORD; do
  printf 'GATE1_%s=%s\n' "$key" "$(openssl rand -hex 32)" >> "$gate1_env"
done
docker compose --env-file "$gate1_env" -p plugent-gate1 config --quiet
docker compose --env-file "$gate1_env" -p plugent-gate1 up -d --wait postgres redis mailpit
docker compose --env-file "$gate1_env" -p plugent-gate1 run --rm migrate
docker compose --env-file "$gate1_env" -p plugent-gate1 exec -T postgres psql -X -U gate1_migrator -d plugent_gate1 -f /gate1/restricted-runtime.sql
docker compose --env-file "$gate1_env" -p plugent-gate1 up -d rails sidekiq
```

Verify Rails health at `http://localhost:3300/health` and actual DB/Sidekiq activity. Finish first-run admin setup using test-only identities and avoid optional marketing registration. Register distinct Owner A and Owner B by the real browser signup UI. Open their confirmation messages in Mailpit at `http://localhost:3802` and verify that each browser session belongs to its own Account. Use an isolated browser profile per Owner, verify native Inbox test conversations in both accounts, then use the supported disposable-account deletion path on a third scratch account. Check that the matching display sequences are created, used and removed. Record whether confirm/reset via the local mail worker succeeds. Capture only status, safe account IDs and test outcomes. Do not save passwords, login headers or token-bearing confirmation links to the report.

For native isolation, call account and conversation endpoints from each session and exercise both allowed own-account access and denied other-account access. Native core tables are still protected by Rails policy. Demonstrate database RLS separately on a disposable new Plugent-style tenant table using the runtime role and real account/member IDs. Test read scope, incorrect insert/update, Staff write rejection and connection reuse with cleared context. Do not describe a probe policy as installed application RLS.

Record the exact image digests, platform, runtime role flags, test statuses and blockers. A team-owned build from the approved source SHA and a second-member repeat are distinct checks from running the official image. The sandbox role has CREATE only in the native schema for its display sequences. Before a non-sandbox design is accepted, record whether native schema CREATE is acceptable or implement a narrower lifecycle adapter. The restricted app role cannot own or create in the separate Plugent probe schema.


## Independent source build and contract acceptance

Ask a second team member to run this from an up-to-date checkout of `dev` on a Docker-enabled host:

```bash
bash plan/gate-1/reproduce-source.sh
```

The script clones pinned upstream `v4.20.3` into its own private working directory, applies the upstream CE build procedure, checks the CE image commit, and runs it as the separate project `plugent-gate1-repro`. The replica uses its own secrets and volumes and listens on `3310` for Chatwoot, `3812` for Mailpit and `35442` for loopback PostgreSQL. It does not replace the original sandbox. If the team fork preserves the verified release tag and commit, the teammate may use `GATE1_SOURCE_REMOTE` to point the clone at that repo.

If the pinned CE image already built and Compose stopped with `GATE1_SOURCE_IMAGE` missing, resume without rebuilding:

```bash
bash plan/gate-1/reproduce-source.sh --reuse-image
```

The runner uses explicit Compose env files for credentials, image selection and replica ports. Its readiness check requires HTTP 200 and the Chatwoot health response on the loopback replica port.

Record the runner name/date, `Verified CE build commit`, `Built image ID`, and `Source-built CE /health: HTTP 200`. Then run a test-only signup and Inbox smoke on the replica, verify the web/worker DB role, and attach status evidence to [Go/No-Go](GO-NO-GO.md). The signup setting can be false on a fresh install despite the Compose variable; temporarily enable it in local Super Admin settings and restore it after the smoke.

Accept the first-slice API/DB rules using the named track rows in the [sign-off packet](API-DB-SIGNOFF.md). Record any change with its owner rather than marking a disagreement accepted.
