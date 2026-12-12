# Phase 2 fictional answer-quality evidence

Recorded December 10, 2026 on `pramit/phase2-photo-acceptance`, base `bcef23a2c17e740d98724204c156302948eb48eb`, with the pending implementation applied in the synthetic checkout. Part 0 archives a prior evaluation. The [working-tree inventory](working-tree-audit.md) distinguishes the implementation from the audit commit.

## Provider and workflow results

| Evidence | Result |
| --- | --- |
| [Gemini smoke](fallback-gemini-smoke.jsonl) and [retry](fallback-gemini-retry.jsonl) | `gemini-3.1-flash-lite` returned HTTP 503 at 1,483 ms. The retry timed out at 5,001 ms. |
| [Groq smoke](fallback-groq-smoke.jsonl) | `openai/gpt-oss-20b` passed the Owner Test Chat path with one provider request. Provider latency was 702 ms, with 809 ms end to end. |
| [First intake attempt](fallback-groq-intake-first.jsonl) and [evaluation](fallback-groq-evaluation.jsonl) | One response triggered manual fallback. A second passed structural validation but grouped four public topics into one draft. The catalogue price stayed at ৳635. Rails withheld the private supplier line from the model. |
| [Owner correction and approval](fallback-manual-approval.jsonl) | The edited receipt policy reached the reply after approval. The draft and private supplier content stayed out of replies. |
| [Reply comparison](fallback-groq-evaluation.jsonl) | Local path 7/7 and Groq-enabled path 6/7 on factual checks. Groq selected an unrelated FAQ about first appointments for an Eid offer question. Some replies repeated fixed opening phrases. Both paths reused the corrected area and read the updated fee. An injected timeout used the local reply within the one-call budget. |

Nine Groq requests had recorded telemetry, with an estimated total of USD 0.00107 before any credits or discounts. The run used authenticated Rails endpoints and the Owner Test Chat preview job. The browser walkthrough and Bangla-speaking human review remain open. Gemini quality remains unverified. The Groq adapter exists here as isolated runner code. Model-written replies remained disabled for real customers.

## Recorded verification

The earlier credential-cleared run returned **152/152 ordinary**, with zero critical flags, provider calls or verdict/reason differences. The focused Rails suite returned **62 examples, 0 failures**. Vue returned **8/8**. The Rails probe returned **32/32** including confirmed context, corrections, current prices and fees, Staff takeover and shop isolation. Standalone M058 returned **1/1**. See the [sanitized regression summary](regression-summary.json) and [ordinary review instructions](../../../docs/team/HOW_TO_RUN.md#ordinary-text-review). The Part 0 audit did not rerun models or scored cases.

## Reproduction

Run from the repo root with the audited implementation loaded in the isolated containers. The archived runners expect `plugent-t1-review`, `plugent-t1-postgres` and `plugent-t1-redis`, with the restricted database grants described in the run guide. The live evaluation expects a prepared `plugent_quality_stage` database with the fictional Owner and catalogue, including `P2-DHK-TAN` and `DEMO-818`. The optional local ordinary baseline belongs in scratch outside Git.

Pass only the selected provider key in the private process environment. The smoke runners temporarily attach the isolated runner to the outbound network and remove that attachment on exit. The ordinary and approval runners clear provider credentials.

```powershell
$evidence = 'plan/evidence/phase2-answer-quality/runners'
& "$evidence/run-fallback-gemini.ps1"
# If unavailable, select Groq before the next test turn.
& "$evidence/run-fallback-groq.ps1" smoke
& "$evidence/run-fallback-groq.ps1" evaluation
& "$evidence/run-fallback-approval.ps1"

# For the prepared synthetic setup only.
& "$evidence/prepare-fallback-regression.ps1"
& "$evidence/verify-tailored-regression.ps1"

docker exec -w /tmp/tracked-source -e POSTGRES_DATABASE=plugent_quality_specs -e GEMINI_API_KEY= -e PLUGENT_GEMINI_MODEL= -e OPENAI_API_KEY= -e GROQ_API_KEY= plugent-t1-spec bundle exec rspec spec/services/plugent/assistant spec/services/plugent/knowledge_drafts_spec.rb
# Run the Vue command from PlugentBrain.
.\node_modules\.bin\vitest.cmd run app/javascript/dashboard/routes/dashboard/plugent
git diff --check
```

## Credential and link audit

The Part 0 scan compared the current configured Gemini and Groq credentials privately against the checked locations and used credential patterns for Google, Groq, OpenAI, Anthropic, AWS, GitHub, Slack, Stripe, private keys and JWTs. It found no current key matches or provider-shaped credentials. Generic assignments matched 24 files in the existing test and fixture directories. Nothing in the added evidence matched those patterns. The scan covered tracked and pending text files, 8,902 reachable Git text objects, 24 local runner artifacts and two container log streams. Reserved data and binaries were excluded. The earlier Gemini test key exposed in chat still needs revocation if it has not already been revoked. Revocation was not verified. [Earlier credential record](../../../docs/team/GEMINI_LIMITS.md)

The audit repaired two machine-local source references while preserving their historical descriptions. It checked 394 repository-relative links and 46 Markdown anchors across 38 documents. The 56 external targets returned HTTP 200 after redirects. An HTTP response does not verify access behind sign-in. Reserved targets were checked by path only. The audited Markdown and evidence use LF. Existing implementation line endings were preserved.
