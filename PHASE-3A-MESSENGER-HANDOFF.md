# Plugent Phase 3A · Messenger showcase handoff

## 1. Get the latest dev

Use **Windows PowerShell**. Install Git and sign in with a GitHub account that has access to `pointfex-hq/plugent`. Choose **one** path.

**First clone** — open PowerShell in the folder where you keep projects.

```powershell
git clone --branch dev https://github.com/pointfex-hq/plugent.git
cd plugent
```

**Existing clone** — open PowerShell in the repository root.

```powershell
git status --short --branch
git remote get-url origin
```

If you have local work, save it first or use a fresh clone in a different folder. Confirm `origin` points to the repo above. On a clean checkout run:

```powershell
git fetch origin
git switch dev
git merge --ff-only origin/dev
```

**Both paths** — run `git rev-parse HEAD origin/dev`. The two SHAs must match. If they differ or Git refuses the update, stop and keep your work. Never force-reset. Pramit’s handoff revision was `3076029`. Use the latest remote `dev` even if it has advanced.

## 2. Run Plugent locally

- [ ] Start Docker Desktop in **Linux containers** mode. Check `docker version`, `docker compose version` and `docker info --format '{{.OSType}}'`. Use Compose with `!reset` support. Check free RAM, disk and ports 3310 and 3812.
- [ ] From the repo root, open [Gate 1 setup](https://github.com/pointfex-hq/plugent/blob/dev/plan/gate-1/README.md#setup). Run the **Setup** PowerShell block only through the closing parenthesis of `$c = @(...)`. Use a private folder outside the repo, change the sample D: path if necessary, and keep the same terminal open. This generates local secrets, builds PlugentBrain from HEAD and defines the Compose arguments. On later runs reuse your private environment file and project name. Back up existing data before migrating.
- [ ] Continue below. Stop on any error. The first pull downloads the database, Redis and Mailpit images.

```powershell
$c += @('-f','plan/gate-1/phase1-local.override.yaml')
docker compose @c pull postgres redis mailpit
docker compose @c up --pull never -d --wait postgres redis mailpit
docker compose @c run --pull never --rm migrate
docker compose @c exec -T postgres psql -X -v ON_ERROR_STOP=1 -U gate1_migrator -d plugent_gate1 -f /gate1/restricted-runtime.sql
Get-Content -Raw plan/gate-1/phase1-runtime.sql |
  docker compose @c exec -T postgres psql -X -v ON_ERROR_STOP=1 -U gate1_migrator -d plugent_gate1 -f -
docker compose @c up --pull never -d rails sidekiq loopback
docker compose @c ps
(Invoke-WebRequest http://localhost:3310/health -UseBasicParsing).StatusCode
```

- [ ] Wait for HTTP 200. Open [Plugent](http://localhost:3310), complete local onboarding and confirm a fictional shop owner via [Mailpit](http://localhost:3812). Follow the Gate 1 walkthrough for temporary signup. Verify the inbox and Owner Test Chat open. If stuck, inspect `docker compose @c logs --tail 80 rails sidekiq` locally. Redact secrets before sharing. Stop with `docker compose @c stop` to keep data.

## 3. Send this to your agent after cloning

> Read this handoff. Help me complete and verify the local setup above if needed. Then **inspect and plan only**. Read AGENTS.md and PlugentBrain/AGENTS.md. In docs/team read STATUS.md, OPEN_ISSUES.md, ARCHITECTURE_OVERVIEW.md and HOW_TO_RUN.md. Check plan/team-workflow.md, plan/03-meta-inbox-handoff.md, relevant SRS sections and the offline handoff and Stage F retest in plan/phase-2-improvements. Follow relevant links and inspect the actual code and tests on current dev.
>
> Scope is **Facebook Messenger only** on one test Page. Trace Page login, webhook verification and routing, Sidekiq, inbox creation, outbound replies and Plugent’s assistant and handoff paths. Start with facebookScopes.js, useFacebookPageConnect.js, facebook_messenger.rb, FacebookEventsJob and SendOnFacebookService. Check what already works. Verify current Meta requirements, callback URL, roles, permissions and safe HTTPS access. The local stack uses an internal network. Explain inbound and outbound connectivity separately.
>
> Return a short gap list, exact setup steps split between Pramit and me, then a detailed implementation plan with file paths, tests, rollback and demo checklist. Flag conflicts with older docs. No implementation, live calls, external messages, public tunnel or GitHub changes yet. Never read private environment files or request secrets in chat.

## 4. Build in this order once the plan is agreed

- [ ] Create a feature branch from updated dev. You already have a Meta developer account. Coordinate app access, test Page and authorized tester roles. Keep development mode and restrict replies to the test Page and approved senders.
- [ ] Prove one incoming Messenger message appears once in the correct Plugent inbox. Reply manually and verify delivery on the phone. Check signatures, duplicate events, echoes, tenant isolation and messaging windows.
- [ ] Connect the existing assistant behind a per-inbox switch, off by default. Start with offline catalogue replies. Verify follow-up memory, safe failure, staff takeover, suppression before send and explicit resume. Keep Owner Test Chat isolated.
- [ ] Demonstrate the round trip and handoff. Share redacted evidence, setup notes and a PR targeting dev. Leave other channels, public rollout, VPS, photos and commerce out of scope.

**Later:** Pramit already has the Phase 2 - V2 True agentic upgrade planned. He’ll implement it after Messenger connects, then rerun the full live tests. Keep live LLM calls off for this assignment.
