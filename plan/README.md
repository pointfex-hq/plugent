# Plugent delivery plan

**Requirements baseline:** [Plugent Main SRS by Team Pointfex](<Plugent Main SRS by Team Pointfex.md>). Check in-scope SRS IDs and acceptance evidence before marking a phase, MVP or handoff complete.

## Decisions to report first

1. **Architecture.** PlugentBrain is the checked-in CE source fork. Vue, Rails, PostgreSQL, Redis and Sidekiq form a modular monolith. Use native Account membership and separate Plugent domain modules. The working SRS architecture replaces the draft React/FastAPI/LangChain/Supabase Auth stack. PostgreSQL RLS on new tenant-owned tables stays in the design and requires A/B sign-off.
2. **Initial agent.** Start in dashboard Test Chat with tenant-scoped, read-only catalogue and knowledge tools. Keep the model behind a provider adapter. Add gated channels and transactional commerce in later phases. Paid or hosted Chatwoot services are outside the baseline.
3. **Scope.** Product photo matching remains Phase 2. Virtual try-on, Wear and Place are dropped. Human handoff keeps timed or indefinite takeover and safe return to AI. An explicitly customer-confirmed COD order starts Pending until the owner accepts it.
4. **Status.** Local Gate 1 passed for the team-owned working-tree image. One successful independent rerun of the published review commit closes Gate 1. Phase 1 catalogue implementation is planned.

The Main SRS records the approved scope direction from the SRS v1.2 draft. See the [requirements map](09-requirements-traceability.md) for affected IDs and acceptance rules. For a review summary, lead with these decisions, then distinguish local evidence, team approvals, and planned work.

## Four phases

| Phase | Workflow | Exit evidence |
| --- | --- | --- |
| [1 · Foundation and setup](01-foundation.md) | Freeze identity, schema and create/list contract. Prove one catalogue item end to end. Add templates, resumable setup, knowledge, private media and Bangla CSV. Prepare provider accounts in parallel. | Two businesses complete the wizard and catalogue demo. Owner can write, Staff can read, outsider denied, RLS verified. Actual Bangla CSV round trip and desktop/360 px evidence. |
| [2 · Grounded AI and discovery](02-ai-product-discovery.md) | Freeze tools and evals. Implement provider adapter, active FAQ and catalogue lookup, language handling, name/SKU and then photo matching. Wire dashboard preview with a failure fallback. | Bangla, English and Banglish evals pass. Facts match tenant records, absent facts get a safe response, hidden/foreign data stays out. Measure photo accuracy, latency and cost. |
| [3 · Channels and handoff](03-meta-inbox-handoff.md) | Use test assets first. Bring up an approved channel and prove delivery and deduplication, then repeat for Messenger, Instagram and WhatsApp. Wire conversation takeover, waiting alerts, timed expiry and explicit resume. | Live channel send/receive, staff takeover and race checks, message-window behavior and expiry evidence. Track scope and provider approval per channel. |
| [4 · Orders, bookings and pilot](04-orders-pilot.md) | Freeze order and booking rules. Store an explicit, version-bound confirmation with stock or slot locking and a receipt outbox. Add dashboard and status history, then rehearse with two businesses. | COD and booking demos, correct receipts and totals, single order per confirmation, safe cancel/restock, restore and rollback rehearsal, pilot sign-off. |

Choose dates after checking Gate 1 closure, four members' availability, and channel approvals. The earlier ten-working-day Phase 1 estimate is a planning target. Keep each phase gated by evidence.

## Review and integration

Proposed personal review branch name: `pramit/plugent-gate1-phase1-handoff`. Create it from the current `dev` baseline when ready to publish. Include reviewed source changes and tracked documentation. Keep local secrets, credentials, test fixtures containing user data, and raw logs out of Git. If the team needs the original SRS and it is still untracked, share the approved copy separately or explicitly approve including it.

Reviewers fetch the named branch, check out its exact commit or an isolated worktree, and follow the [local Gate 1 guide](gate-1/README.md). Attach safe evidence and record approval or requested changes. Open a draft PR from the review branch into `dev` when ready. Merge to `dev` only after team acceptance. Leave `main` out of this review and integration sequence.

After Pramit publishes the branch, a reviewer with repository access can clone it directly:

```powershell
git clone --branch pramit/plugent-gate1-phase1-handoff --single-branch https://github.com/pointfex-hq/plugent.git
Set-Location plugent
git rev-parse HEAD
```
