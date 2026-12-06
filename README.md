# Plugent

**Requirements baseline:** [Plugent Main SRS by Team Pointfex](<plan/Plugent Main SRS by Team Pointfex.md>). Check in-scope SRS IDs and acceptance evidence before marking a phase, MVP or handoff complete.

## Read this first

Start with the [team workflow and Gate 1 assignment](plan/team-workflow.md) and the [cleanup report by phase and owner](plan/README.md#cleanup-report-and-release-decisions).

Plugent now uses the source-included Chatwoot Community Edition core as a Rails/Vue modular monolith. Build and run the team-owned PlugentBrain image. The first AI milestone is a grounded sales and support assistant over approved business facts and catalogue data. Photo matching remains in scope, virtual try-on is dropped, and the SRS handoff and COD order behavior still applies.

The clean local Gate 1 run passed. Formal Go awaits one successful independent reproduction of the published review commit. Start from the review branch once Pramit shares it, then use the local bootstrap guide. The review targets `dev`. `main` is outside this review.

- [Scope decisions and four-phase roadmap](plan/README.md)
- [Clean Gate 1 evidence](plan/gate-1/GO-NO-GO.md) · [Run on your PC](plan/gate-1/README.md) · [Sign-offs](plan/gate-1/API-DB-SIGNOFF.md)
- [Phase 1 assignments and handoffs](plan/01-foundation.md) · [SRS traceability changes](plan/09-requirements-traceability.md)
- [PlugentBrain source provenance](PlugentBrain/SOURCE-IMPORT.md)

## First reply when reviewing with an AI agent

For a repository review or onboarding summary, lead with what changed from the SRS, what Gate 1 proved, what the team still must approve, and the next task for the assigned track. Label planned work and verified results accurately. A request to read or summarize these files is a documentation review.
