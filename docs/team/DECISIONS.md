# Decisions

## 14 December 2026 · Priority and approval boundary

Focus on reliable seller conversations. Keep photos optional for small development checks and defer advanced visual architecture. The [proposed sequence](../../plan/phase-2-remaining.md) does not amend acceptance criteria. The owner retains the final decision in [#50](https://github.com/pointfex-hq/plugent/issues/50). [Current status](STATUS.md)

Dates use the repository checkpoint dates. Approvals refer to the decision listed and do not imply team release sign-off.

| Date | Decision | Alternatives and reason | Approver/evidence |
| --- | --- | --- | --- |
| By Dec 7, 2026 | Extend Chatwoot CE as PlugentBrain | A rewrite would discard the working inbox, accounts and permissions. Keep CE internals and licence notices. | Orion, direction recorded in the [SRS](<../../plan/Plugent Main SRS by Team Pointfex.md>) and [workflow](../../plan/team-workflow.md), `bbf4270` |
| Dec 9 | Rails decides, the model can phrase. Use one thin Rails REST adapter without LangChain | A framework or model-driven tool loop adds moving parts, cost and less predictable answers. | Orion, approved blueprint direction. `88bc0f1`, [blueprint](../AI_ENGINE_ARCHITECTURE_PLAN.md) |
| Dec 9 | Gemini primary, Claude optional comparison | Multiple live providers add setup and operational work. | Orion, approved blueprint direction. [Blueprint](../AI_ENGINE_ARCHITECTURE_PLAN.md) |
| Dec 9 | Two fees, DNCC/DSCC inside and confirmed areas outside. Use the flat fee until both are set | A third zone and model-guessed places add ambiguity. Unknown or border areas ask for clarification. The checked mapping is pilot-only. | Orion, P2-01. `de05404`, [contract](../P2-01_TEST_CHAT_CONTRACT.md), [mapping](../../PlugentBrain/config/plugent_delivery_zones.json) |
| Dec 9 | Template first with at most one model call | Waiting on Gemini to answer known facts turned timeouts into customer failures. Rails can always render verified facts. | Orion, approved `d329b2d`; [results](../P2-03_FOLLOWUP_REVIEW.md) |
| Dec 9 | Keep v1, preserve frozen v2 review cases and reserve a separate holdout | Tuning on a holdout removes its value as an independent check. Original holdout was used once and is now frozen. | Orion, P2-01/P2-03. [Merge audit](../P2-01_EVAL_V2_MERGE.md), [holdout evidence](../P2-03_HOLDOUT_RESULTS.jsonl) |
| Dec 9 checkpoint | Defer independent Gate 1 while local implementation continues | Waiting would delay local work. Gate 1 Go was subsequently recorded at `cbdff1f`. Phase and team acceptance remain separate. | Orion, [local evidence](../../plan/evidence/phase1-progress.md), [recorded Gate decision](../../plan/gate-1/GO-NO-GO.md) |
| Dec 10 | Authorized Groq for the isolated fictional evaluation after bounded Gemini smoke failure | Select one provider before each test turn and use the grounded local reply on failure. Model-written replies remain disabled for real customers. | User authorization, [fictional evidence](../../plan/evidence/phase2-answer-quality/README.md) |
| Dec 10 | Separate verified source facts from optional model phrasing and keep the open-question tier off by default | Rails splits and screens Owner intake, checks dated offers and expands verified fact slots. Synthetic provider results support review before rollout. | Phase 2 checkpoint, [reply validation](../../plan/evidence/phase2-answer-quality/open-question-validation.md) |
