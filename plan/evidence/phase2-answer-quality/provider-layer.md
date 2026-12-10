# Part 1 provider layer review

December 10, 2026 · Fictional Phase 2 evaluation only

## Contract and reliability

Gemini and Groq implement one Rails adapter contract for versioned prompts, structured model output, normalized usage, bounded timing and sanitized errors. Rails still resolves, validates and renders shop facts. The server reads credentials and model IDs from its environment. The per-shop model flag remains off by default.

The adapter starts with one configured provider and a five-second absolute deadline. An explicit HTTP 429 or 503 received within one second can use the configured alternate with the original deadline. A timeout, malformed response, ambiguous network error or other HTTP status returns the local result. This yields at most one successful provider response per turn and at most two HTTP attempts. Provider billing for a rejected request is outside the app's visibility. HTTP retries are disabled. Each attempt records provider, model, status, usage, timing and sanitized failure reason. Three consecutive provider failures open the per-process circuit for 30 seconds. One trial can run after cooldown. The circuit is independent across worker processes.

| Server variable | Use |
| --- | --- |
| `GEMINI_API_KEY`, `PLUGENT_GEMINI_MODEL` | Gemini credentials and model selection |
| `GROQ_API_KEY`, `PLUGENT_GROQ_MODEL` | Groq credentials and model selection |
| `PLUGENT_PRIMARY_PROVIDER` | `gemini` (default) or `groq` |
| `PLUGENT_FALLBACK_PROVIDER` | Explicit alternate. An unset value leaves failover off. |
| `PLUGENT_GEMINI_DAILY_MICRO_BDT` | Existing per-shop daily model budget, shared by either provider. |

Gemini uses minimum thinking with 256 output tokens for a customer turn and 768 for drafts. Groq uses low reasoning with 512 completion tokens for a customer turn and 1,500 for drafts. Groq's completion cap includes reasoning. Exact prices, stock, fees and policy claims still come from Rails.

## Limits and capacity

| Model | Active account evidence | RPM | TPM | RPD | TPD |
| --- | --- | ---: | ---: | ---: | ---: |
| `gemini-3.1-flash-lite` | Current plan unverified. AI Studio account limits were unavailable and the smoke returned 503. | Unverified | Unverified | Unverified | Unverified |
| `openai/gpt-oss-20b` | Billing plan unverified. Live headers exposed daily-request and per-minute token limits. | 30 published free-tier baseline | 8,000 observed | 1,000 observed | 200,000 published free-tier baseline |

The Groq smoke used 525 input, 60 visible output and 136 reasoning tokens. At 721 tokens per model reply, 8,000 TPM supports at most **11 replies/minute** and the published free 200,000 TPD supports **277 replies/day**, before other traffic, retries or reserve overhead. At the earlier 780-token comparison size the corresponding bounds are **10/minute** and **256/day**. Gemini provides no successful token or quota sample here. Its live throughput cannot be estimated from this run.

The SRS requires 50 concurrent conversations. At one model turn per conversation per minute, that implies 50 RPM and roughly 36,050 TPM at the measured smoke size. Groq's observed quota does not support that load. Local answers can serve turns without consuming model quota. Keep pilot customer data off free tiers. Before a model-assisted pilot, verify the selected project's paid limits and retention settings, then load-test both steady traffic and bursts against the SRS. Groq lists 1,000 RPM and 250,000 TPM for its Developer plan model SKU. These are published figures rather than an account entitlement. [SRS](<../../Plugent Main SRS by Team Pointfex.md>) · [Google rate limits](https://aistudio.google.com/docs/rate-limits) · [AI Studio console](https://aistudio.google.com/rate-limit) · [Groq quota headers and free limits](https://console.groq.com/docs/rate-limits) · [Groq limits console](https://console.groq.com/settings/limits)

## Model comparison

| Isolated smoke | Result | Provider / Rails latency | Role and cost |
| --- | --- | --- | --- |
| Gemini 3.1 Flash-Lite | HTTP 503. Returned correct local product price and delivery fee. | 1,352 ms / 1,415 ms | No billed estimate from missing usage. Listed input/output price is USD 0.25/1.50 per million. |
| Groq GPT-OSS 20B | HTTP 200. Validated the Banglish reply through GroundedReply. | 419 ms / 479 ms | USD 0.00015981 estimated at USD 0.17/0.36 per million input/output. |

The Groq reply preserved ৳635 and ৳60 but repeated its fixed delivery frame. GPT-OSS 20B is the measured baseline because it validated the existing structured contract with low latency. GPT-OSS 120B is the production comparison candidate for reasoning and language quality. Qwen3.8 27B is a preview-only multilingual comparison candidate. Compare Bangla and Banglish fluency, dictation errors, relevance and grounding before any model decision. Neither alternate was evaluated here. [Groq production and preview models](https://console.groq.com/docs/models) · [Groq model pricing](https://console.groq.com/docs/model/openai/gpt-oss-20b) · [Gemini pricing](https://ai.google.dev/gemini-api/docs/pricing)

[Gemini smoke telemetry](part1-gemini-smoke.jsonl) · [Groq smoke telemetry](part1-groq-smoke.jsonl)

## Privacy and key hygiene

As checked December 10, Google permits product improvement and human review of unpaid Gemini API input and output under the applicable unpaid terms. Paid Gemini API input and output are excluded from product improvement under the paid terms. Google's abuse policy describes 55-day prompt, context and output retention for abuse monitoring and possible authorized employee review of flagged content. Verify the project's active billing terms and any contractual exceptions before processing customer data. [Gemini API terms](https://ai.google.dev/gemini-api/terms) · [Gemini abuse monitoring](https://ai.google.dev/gemini-api/docs/usage-policies)

Groq's public inference policy, covering its standard service, says it does not retain inputs or outputs by default and does not use customer data for its own model training. Reliability or abuse investigations can retain data for up to 30 days, subject to legal requirements. Zero Data Retention is available to all customers and the project's setting was unverified. The public materials do not establish a tier-specific guarantee against human access for permitted investigations. Confirm review access and ZDR in the intended deployment before customer traffic. [Groq data controls](https://console.groq.com/docs/your-data) · [Groq Trust Center](https://trust.groq.com/faq)

The private root environment had the two API key names expected by the app. The model IDs were supplied separately in the isolated runner environment. Git tracks no exact `.env` file. The local primary checkout needed a shared Git exclusion for its root `.env`. This change also provides repository exclusions for Git and for the root, Rails and photo Docker contexts. The isolated image audit found no copy of the private environment or configured key values in the application roots or inspected image metadata. The spec image contains an unrelated dependency `.env` with no provider assignments. Unchecked historical images and layers are outside this evidence.

## Reproduction

Before splitting the original working tree, Rails passed 62 examples with no failures, Vue passed 8/8, ordinary review passed 152/152 with zero critical flags or provider calls, the P2-03 probe passed 32/32, and standalone M058 passed. After Part 1, the focused Rails suite passed 78 examples with no failures, including both shared adapter contracts and dual-provider fallback. The provider lint set had zero offenses across nine files. Ordinary review again passed 152/152 with zero critical flags, provider calls or verdict and reason-code differences. P2-03 passed 32/32 and M058 passed. These runs used synthetic data and cleared provider keys.

The [ordinary and Rails probes](runners/verify-tailored-regression.ps1) use the documented isolated containers and cleared provider credentials. For one fictional provider smoke with the chosen key and model ID already set in the private process environment, run from the repository root after loading this checkout into the isolated review container.

```powershell
# Select one value: gemini or groq.
& 'plan/evidence/phase2-answer-quality/runners/run-provider-layer-smoke.ps1' groq
docker exec -w /tmp/tracked-source -e POSTGRES_DATABASE=plugent_quality_specs -e GEMINI_API_KEY= -e PLUGENT_GEMINI_MODEL= -e GROQ_API_KEY= -e PLUGENT_GROQ_MODEL= -e OPENAI_API_KEY= -e PLUGENT_FALLBACK_PROVIDER= plugent-t1-spec bundle exec rspec spec/services/plugent/assistant spec/services/plugent/knowledge_drafts_spec.rb
git diff --check
```
