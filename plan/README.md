# Plugent delivery plan

Use the [Phase 2 improvement plan](phase-2-improvements/README.md) for the current scope, delivery order and review gates.

> **Four-phase roadmap.** [Current team status](../docs/team/STATUS.md#start-here) · [Remaining Phase 2 plan](phase-2-remaining.md) · [Open issues](../docs/team/OPEN_ISSUES.md)

## Cleanup report and release decisions

**Gate 1 Go is recorded** at `cbdff1f` for the independent run at `f498779`. Use the [decision](gate-1/GO-NO-GO.md), [team workflow](team-workflow.md) and [current evidence](../docs/team/STATUS.md) to brief each teammate. [Architecture](../docs/team/ARCHITECTURE_OVERVIEW.md) · [Team status](../docs/team/STATUS.md) · [Next tickets](../docs/team/OPEN_ISSUES.md#next-tickets-in-dependency-order).

This register covers the known fork findings and the checks due on newly built features. Each owner updates their row in the implementation PR with the tested commit, result and evidence link. A verifies the evidence on integration before marking it closed. A phase milestone alone never closes a row.

| ID and deadline | Finding and decision | Owner and evidence needed to close |
| --- | --- | --- |
| C01 · Phase 1 | **Open.** The [Dockerfile](../PlugentBrain/docker/Dockerfile) requires `PLUGENT_REVISION`. The development and test Compose builds omit it. Gate 1 passes it explicitly. | A supplies the checkout SHA in both build workflows. B verifies both build entry points and the revision in the resulting images. |
| C02 · Phase 1 | **Open.** The [Hub spec](../PlugentBrain/spec/lib/chatwoot_hub_spec.rb) expects removed network methods. Known registration, version check, hosted support and push relay paths were removed from the candidate. | C replaces stale expectations with tests of retained local behavior and zero hosted calls on affected paths. A reviews test results with external requests blocked. |
| C03 · Phase 1 | **Partial.** Gate 1 verified Plugent onboarding and signup. Check sign-in, reset, email sender, catalogue, navigation, help links and upgrade prompts as Phase 1 screens land. | D records browser and mail evidence plus attempted external hosts. A reviews. Route any newly found channel-specific link to C06 with its location. |
| C04 · Phase 1 baseline, recheck at release | **Retain deliberately.** The fork excludes enterprise sources and preserves original notices. Existing task names such as `db:chatwoot_prepare` have callers. | B inventories compatibility names and preserves notices. A checks the CE image and successful migrations. A renamed entry point needs an alias and fresh-install and upgrade checks. [Import record](../PlugentBrain/SOURCE-IMPORT.md) |
| C05 · Phase 2 | **Integrated for preview.** The provider adapter supports configurable models. Live account limits, data handling and fallback readiness require verification. Keep paid assistant features, hosted AI and generated try-on outside the product. | C owns adapter and fallback. B verifies tenant-scoped tools, D tests Test Chat and quota failure, A reviews provider usage and permitted destinations. |
| C06 · Phase 3 | **Open.** The [dashboard URL constants](../PlugentBrain/app/javascript/dashboard/constants/globals.js) point Meta restriction screens to a Chatwoot status page. | D replaces destinations with Plugent guidance. C reviews channel errors. D exercises the setup and restricted states on each supported channel with external requests recorded. |
| C07 · Before first shared deployment, at latest Phase 3 staging | **Open.** The [inherited production manifest](../PlugentBrain/docker-compose.production.yaml) selects an upstream app image. | A prepares a release manifest using the team-built image pinned by digest. B verifies rendered config, identical running Rails/Sidekiq digest, private services, and team control of secrets. Pull this task forward if staging starts earlier. |
| C08 · Phase 3 | **Planned.** Plugent must operate Meta integrations and handoff with team-managed provider credentials and client-authorized assets. | A owns credentials and approval evidence, B verifies signatures and account isolation, C verifies manual/AI sends and handoff races, D demonstrates the three channel journeys. Keep credentials outside Git. |
| C09 · Phase 4 | **Planned release verification.** Check pilot-facing order screens, status history and receipts for Plugent branding. Recheck image provenance, paid-feature exclusion and permitted network destinations on the release candidate. | D checks UI and receipts, C verifies order/booking retries, B verifies restore and tenant boundaries, A records the release digest, rollback rehearsal and two-business pilot evidence. |

**Requirements baseline:** [Plugent Main SRS by Team Pointfex](<Plugent Main SRS by Team Pointfex.md>). Check in-scope SRS IDs and acceptance evidence before marking a phase, MVP or handoff complete.

## Decisions to report first

1. **Architecture.** PlugentBrain is the checked-in CE source fork. Vue, Rails, PostgreSQL, Redis and Sidekiq form a modular monolith. Use native Account membership and separate Plugent domain modules. The working SRS architecture replaces the draft React/FastAPI/LangChain/Supabase Auth stack. PostgreSQL RLS on new tenant-owned tables stays in the design and requires A/B sign-off.
2. **Initial agent.** Start in dashboard Test Chat with tenant-scoped, read-only catalogue and knowledge tools. Keep the model behind a provider adapter. Add gated channels and transactional commerce in later phases. Paid or hosted Chatwoot services are outside the baseline.
3. **Scope.** Product photo matching remains Phase 2. Virtual try-on, Wear and Place are dropped. Human handoff keeps timed or indefinite takeover and safe return to AI. An explicitly customer-confirmed COD order starts Pending until the owner accepts it.
4. **Status.** Phase 2 engineering is in dev. Independent acceptance and sign-off remain open. The independent Gate 1 run passed and Go is recorded. Phase 1 catalogue has local and independent browser evidence. Phase 1 contract approval, staging and accepted integration are tracked separately. [Status](../docs/team/STATUS.md)

The Main SRS records the approved scope direction from the SRS v1.2 draft. See the [requirements map](09-requirements-traceability.md) for affected IDs and acceptance rules. For a review summary, lead with these decisions, then distinguish local evidence, team approvals, and planned work.

## Four phases

| Phase | Workflow | Exit evidence |
| --- | --- | --- |
| [1 · Foundation and setup](01-foundation.md) | Freeze identity, schema and create/list contract. Prove one catalogue item end to end. Add templates, resumable setup, knowledge, private media and Bangla CSV. Prepare provider accounts in parallel. | Two businesses complete the wizard and catalogue demo. Owner can write, Staff can read, outsider denied, RLS verified. Actual Bangla CSV round trip and desktop/360 px evidence. |
| [2 · Grounded AI and discovery](02-ai-product-discovery.md) | Owner Test Chat, provider adapters, scoped tools, conversation memory and optional photo suggestions are integrated. [Remaining work](phase-2-remaining.md) focuses on reply reliability and evaluation. | Bangla, English and Banglish evals pass. Facts match tenant records, absent facts get a safe response, hidden/foreign data stays out. Measure photo accuracy, latency and cost. |
| [3 · Channels and handoff](03-meta-inbox-handoff.md) | Use test assets first. Bring up an approved channel and prove delivery and deduplication, then repeat for Messenger, Instagram and WhatsApp. Wire conversation takeover, waiting alerts, timed expiry and explicit resume. | Live channel send/receive, staff takeover and race checks, message-window behavior and expiry evidence. Track scope and provider approval per channel. |
| [4 · Orders, bookings and pilot](04-orders-pilot.md) | Freeze order and booking rules. Store an explicit, version-bound confirmation with stock or slot locking and a receipt outbox. Add dashboard and status history, then rehearse with two businesses. | COD and booking demos, correct receipts and totals, single order per confirmation, safe cancel/restock, restore and rollback rehearsal, pilot sign-off. |

Choose dates after checking Gate 1 closure, four members' availability, and channel approvals. The earlier ten-working-day Phase 1 estimate is a planning target. Keep each phase gated by evidence.

## Review and integration

Use current dev for new work. The historical Gate 1 review branch is `pramit/plugent-gate1-phase1-handoff`. Keep credentials, private fixtures and raw logs out of Git. The Main SRS Markdown file is the shared baseline.

For Gate 1 reproduction only, reviewers fetch the named branch, check out its exact commit or an isolated worktree, and follow the [local Gate 1 guide](gate-1/README.md). Attach safe evidence and record approval or requested changes. Open a draft PR from the review branch into `dev` when ready. Merge to `dev` only after team acceptance. Leave `main` out of this review and integration sequence.

Reviewers can clone the branch directly. For the Gate 1 run, check out the candidate pinned in the team workflow after cloning:

```powershell
git clone --branch pramit/plugent-gate1-phase1-handoff --single-branch https://github.com/pointfex-hq/plugent.git
Set-Location plugent
git rev-parse HEAD
```
