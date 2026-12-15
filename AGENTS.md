# Working on Plugent

Use the [v4 engineering plan](plan/phase-2-improvements/README.md) for steps 01–25. Phase 2.5 and Phase 2.6 are merged into `dev`; follow [Stage A decisions](plan/phase-2-improvements/2.7-owner-decisions.md) for Phase 2.7 work.

Read [team status](docs/team/STATUS.md#start-here) first, then [open work](docs/team/OPEN_ISSUES.md), [architecture](docs/team/ARCHITECTURE_OVERVIEW.md) and [workflow](plan/team-workflow.md). For application changes also follow [PlugentBrain instructions](PlugentBrain/AGENTS.md#plugent-task-entry).

- Check the assigned issue and revision. Start new work from current dev. Historical review branches and completed checklists are for reproduction only.
- The [numbered roadmap](plan/phase-2-remaining.md) tracks planned work. Prioritize seller conversations and reliability. Phase 2.7 targets text-only Owner Test Chat acceptance (`Q3`); preserve photo code with explicit disablement.
- Preserve tenant isolation, approved seller evidence and the accepted-turn boundary. Use fictional data in Test Chat. Keep secrets and independent holdouts out of development.
- For authorized live LLM tests (off during Stage B; written approval and caps required in Stage F/G), default to Torve AI (`laguna-xs-2-1`) through the existing `openai_compatible` adapter. Load credentials server-side from the repository root’s `.env.torveai`. Never print or commit the key.
- Distinguish implementation, local tests, independent acceptance and owner approval. Record evidence and unresolved failures. Do not infer release approval or customer activation from a merge.
