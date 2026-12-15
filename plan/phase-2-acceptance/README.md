# Phase 2 acceptance packet

> Formal acceptance packet. A small development photo trial cannot close the independent gate. [Current status and evidence](../../docs/team/STATUS.md#start-here)

Status: **not acceptance-ready: the public visual quality gate failed**. The scored candidate found 79/120 positives and falsely accepted 84/120 negatives. [Frozen result, attempted improvements and reproducible inputs](../evidence/phase2-answer-quality/public-photo-benchmark-20261211.md).

The engineering fixes and local evidence are in the [audit and bug ledger](../../docs/team/PHASE2_LOCAL_AUDIT.md). Use a committed, clean candidate for acceptance. A successful preflight freezes configuration and identity; it does not provide a human sign-off, photo accuracy result or deployment-host approval.

## 1. Freeze the candidate

Use Bash from the repository root and the existing isolated local setup. Keep credentials, photos, captures and receipts outside Git. The defaults below name Naim's local stack; substitute the Compose project on another PC.

```bash
set -euo pipefail
candidate=$(git rev-parse HEAD)
test -z "$(git status --porcelain)"
image="plugentbrain:acceptance-$candidate"
docker build --build-arg "PLUGENT_REVISION=$candidate" \
  -f PlugentBrain/docker/Dockerfile -t "$image" PlugentBrain
```

Set `GATE1_SOURCE_IMAGE` in the private Compose environment to that image tag, then recreate Rails, Sidekiq and the loopback relay with the base, source-image, loopback, Phase 1 and (when visual matching is in scope) photo overrides. Keep PostgreSQL, Redis, and existing fixtures. Follow [local setup](../../docs/team/HOW_TO_RUN.md) and [photo setup](../../docs/team/P2_PHOTO_LOCAL_RUN.md). Back up PostgreSQL before running migrations, apply pending migrations as the migrator role (including `20261215143000_add_plugent_knowledge_gaps.rb`, whose `down` migration drops `plugent.knowledge_gaps`), and apply **only** the grant script matching your target runtime role (`PlugentBrain/db/plugent/runtime_grants.sql` with `-v runtime_role=<role>`, or `plan/gate-1/phase1-runtime.sql` for `gate1_runtime`) before starting runtime services.

Create an external receipt after the services are ready:

```bash
scratch="$HOME/.local/state/plugent-phase2-acceptance/$candidate"
mkdir -p "$scratch"
chmod 700 "$scratch"
python3 plan/phase-2-acceptance/preflight.py \
  --project plugent-naim-phase2 \
  --runtime-role plugent_runtime \
  --database plugent_production \
  --migrator-role plugent_migrator \
  --expected-profile-fingerprint "$approved_profile_sha256" \
  --fixture-manifest "$scratch/fixtures.json" \
  --text-only \
  --output "$scratch/preflight.json"
```

Preflight requires a clean checkout, exact running revision in both application services, matching images, the configured restricted runtime role (`NOSUPERUSER NOBYPASSRLS`), pgvector, explicit Plugent table inventory (including `knowledge_gaps`), forced Plugent RLS, behavioral restricted-role checks, and memory-backed upload scratch. Under `--text-only` (Stage A `Q3` scope), it verifies `PLUGENT_PHOTO_MATCHING_DISABLED=true` and absent `PLUGENT_PHOTO_ENCODER_URL` across both Rails and Sidekiq while keeping all security, database, image, and revision checks active. Both modes require volatile photo Redis with memory-backed `/data`. Photo mode also checks the read-only encoder model checksum. Pin the seeder manifest externally before the run. Its `shops` array contains numeric account_id and owner_id pairs and its `sha256` covers catalogue items, variants, settings and knowledge. Both application containers run a fresh Rails probe with a rolled-back gap write and an actor visibility check. The probe checks configuration at launch and cannot attest to an already running process after an environment change. It records only selected safe fields. The receipt always says `pending_independent_review`.

Freeze the eligible catalogue, approved reference photos, model and thresholds for scoring. Record catalogue/variant/stock revisions and file checksums with the receipt. A change to application code, index generation, catalogue eligibility, references or thresholds requires a new freeze and appropriately new independent scoring. Preserve locked and reserved datasets and their historical scores.

## 2. Engineering gate

The [local audit](../../docs/team/PHASE2_LOCAL_AUDIT.md) records the reproduced ordinary, development-conversation, Rails, Vue, role/isolation, browser, photo lifecycle, worker load and restore results. Review its scope and image identities before reusing evidence. Repeat affected checks on the candidate when code changes; repeat full load and restore on the chosen deployment host.

Useful focused commands (use the prepared isolated Rails test container, never the application database):

```bash
docker exec plugent-naim-checks bundle exec rspec spec/services/plugent
pnpm --dir PlugentBrain exec vitest run app/javascript/dashboard/routes/dashboard/plugent
node --test plan/evidence/phase2-answer-quality/runners/verify-preview.spec.cjs
python3 -B -m unittest discover -s plan/phase-2-acceptance -p 'test_*.py'
git diff --check
```

The ordinary 152-case review and 55 published development conversations run with provider keys cleared and the documented scratch databases. Their commands and fixture boundaries are in [How to run](../../docs/team/HOW_TO_RUN.md) and [development evidence](../evidence/phase2-answer-quality/fresh-evaluation.md#reproduce-local-results). They do not substitute for independent language or visual scoring.

## 3. Independent visual gate (EXCLUDED under Stage A Q3 text-only decision unless re-entered)

Under [Stage A Decision Q3](../phase-2-improvements/2.7-owner-decisions.md), Phase 2.7 proceeds as **text-only acceptance** with photo matching explicitly disabled for existing and newly provisioned shops, upload rejection verified, and 7-day deletion obligations preserved. A skipped visual evaluation remains **EXCLUDED** and is never credited as a pass.

Re-entry into visual acceptance requires supplying 120 fresh positives and 120 negatives, separated from development and references. Use two approved reference views per SKU. Include alternate views, unrelated images, close lookalikes and wrong-shop cases. The reviewer supplies the complete eligible SKU allowlist per shop and verifies hidden, removed, sold-out and ineligible candidates against the frozen catalogue.

Use the manifest and Owner-file schema in [How to run](../../docs/team/HOW_TO_RUN.md#independent-photo-evaluation). Every case must be caption-free. The runner validates the entire manifest before logging in and refuses incomplete or unbalanced sets. Known SKU/caption lookups are separate product smoke checks and cannot count toward visual recall.

```bash
set -o pipefail
node plan/evidence/phase2-answer-quality/runners/verify-preview.cjs \
  photos http://127.0.0.1:3310 "$scratch/owners.json" "$scratch/photos.json" \
  | tee "$scratch/photo-results.jsonl"
```

Require at least **102/120 top-three hits**, at most **6/120 false acceptances**, and **zero foreign, hidden, removed or ineligible candidates**. A failed gate returns a nonzero exit. Review per-case ranks and Wilson intervals. Do not tune the frozen candidate on these captures and then report the same set as independent evidence. Set the documented 300-attempt shop budget for this scoring run, and test normal quota behavior separately.

Cold authentication of many Owners may pause on `Retry-After`; setup time is excluded from reply timing. The runner keeps authentication protections enabled. Do not clear real users' throttles for acceptance.

## 4. Language and operational gates

- A named Bangla-speaking reviewer assesses saved samples and newly worded Bangla, Banglish, English and mixed two-turn conversations. Cover variant and delivery corrections, unknown facts, published service quotes, booking requests, payment proof and staff handoff. Record correctness, naturalness, clarification, sources and waiting-state suppression. The local `language-samples.md` is explicitly unreviewed input.
- On the selected host, use the normal Sidekiq worker for 100 turns across 50 concurrent conversations. Require all 100 completed, mean first reply below 10 seconds and at least 95 within 30 seconds. Capture p50/p95, queue time, memory samples/peaks and restarts. Local-PC measurements are not another host's capacity evidence.
- Rehearse deletion and recovery with that host's real PostgreSQL, queue, native/object storage, snapshots and log retention. Restore volatile photo storage empty and replay outstanding deletion receipts before workers or users resume. Verify no deleted or missing photo returns cards and confirm the seven-day policy for all recoverable copies.
- Optional model pilot approval remains separate. Verify provider account limits, billing, privacy/retention, key rotation and rollback before real customer use. Keep the local deterministic baseline available.

## 5. Sign-off

Fill [SIGNOFF.md](SIGNOFF.md) with named reviewers and evidence. The product/deployment owner decides acceptance only after the required gates pass. Missing data, reviewers or host evidence remains pending. Phase 1 contract approvals, Phase 3 live inbox delivery/notification and Phase 4 orders/bookings/receipts remain separate decisions.
