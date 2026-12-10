# Phase 2 fresh fictional evaluation

December 10, 2026 · Runner isolated from live channels and customer data

## Method

The [case fixture](fresh-conversations.json) contains 40 new two-turn fictional dialogues across fashion, general retail and service shops. Five scripted personas ran three times each on every available path, adding 15 two-turn conversations. The local-only and Groq paths used the same dated offers, current catalogue, variants, fees and policies on fresh conversation keys. Shop settings remained default-off. The isolated runner enabled the open-question rules explicitly for both paths and enabled model calls only for the selected provider path. Automatic provider switching was disabled during measurement.

A diagnostic batch exposed a shared clarification template with two questions on four turns per path. Part 3 was corrected and verified with a separate focused case. The diagnostic set was set aside and the replacement fixture was written before scoring. The 65 diagnostic Groq attempts cost an estimated USD 0.00637035 and are separate from the reported scores. No application change was made against the replacement set. The locked and holdout sets were untouched.

The scorer checks source references against a fixture ledger scoped to each shop, exact amounts and expected stock sources, exclusions for drafts and private or expired data, guard outcomes, offer relevance, and unsupported claims. A conversation is full when every required check passes, partial when only some pass, and fail when a critical check fires or no required check passes. The classifier does not establish subjective usefulness or linguistic quality. [All replies and metrics](fresh-summary.json) · [Every miss and provider fallback](fresh-misses.md) · [25 samples for language review](fresh-samples.md)

## Results

| Path | Fresh dialogues full / partial / fail | Persona runs full / partial / fail | All conversations full / partial / fail | Reply p50 / p95 |
| --- | --- | --- | --- | --- |
| Local only | 22 / 14 / 4 | 12 / 3 / 0 | 34 / 17 / 4 | 14 / 27 ms |
| Groq GPT-OSS 20B | 22 / 14 / 4 | 12 / 3 / 0 | 34 / 17 / 4 | 320 / 784 ms |

Both paths had 81 full turns and 29 partial turns, with zero critical flags under the scorer. Each scored 61.8% full conversations. Groq made 60 attempts. It returned HTTP 200 on 58 of 60, with 53 outputs accepted and 51 replies rendered as tailored prose. Five outputs failed validation and two HTTP 400 responses fell back locally. Groq's adapter p50/p95 was 523/876 ms. Across 110 turns, Groq used 23,949 input, 2,087 visible output and 2,292 reasoning tokens, and an estimated USD 0.00564777. That is 257.53 tokens and USD 0.00005134 per reply including local turns, or 472.13 tokens and USD 0.00009413 per turn with an attempt. The deterministic path made zero provider calls. [Local results](local-fresh.jsonl) · [Groq results](groq-fresh.jsonl)

The candidate did not improve the measured conversation verdicts. Some Bangla suffixes joined to SKUs prevented lookup, including the published Puja test. Variant corrections without a repeated product and several delivery rephrasings lost context. Both paths also missed some service handoff and body matching requests. The two variants reported as wrong for dialogue 11 were catalogue numbers for the wrong level of detail. The scorer records those as contextual misses. Its critical-money check catches values outside a shop's verified ledger. The [miss ledger](fresh-misses.md) lists every unmet check and fallback.

Gemini's bounded smoke returned HTTP 503 in 537 ms at the adapter, and the local grounded reply was returned in 631 ms. Gemini did not run the conversation set. Live Groq headers reported 8,000 TPM and 1,000 RPD. Account billing, active RPM and TPD remain unverified. At 472 tokens per attempted reply, observed TPM alone supports about 16 replies per minute before other traffic or overhead. The prior 721-token smoke size supports 11. Neither bound meets the SRS example of 50 simultaneous conversations each needing one model turn per minute. [Gemini smoke](part4-gemini-smoke.jsonl) · [Provider and limits checkpoint](provider-layer.md)

The Groq intake smoke returned five separate unpublished drafts through the authenticated Owner endpoint, including one private item and one expiry review. Provider latency was 665 ms with 474 input, 254 output and 110 reasoning tokens, estimated at USD 0.00021162. The model was enabled only temporarily in the synthetic shop. [Draft smoke](part4-draft-smoke.jsonl)

## Regression gates

The final synthetic regression passed 152/152 ordinary with zero critical flags, zero provider calls and zero verdict or reason-code changes. The restricted-role Rails probe passed 32/32 including Rajshahi and POLO-01 size M context, corrections, stock and current fees, Staff and tenant scope. Standalone M058 passed 1/1. The open-question probe passed 4/4. Rails returned 85 examples with no failures and Vue returned 8/8. The desktop and mobile walkthrough used the actual Setup and Owner Test Chat components with a minimal isolated Vite shell. [Screenshots and browser commands](knowledge-intake-browser/README.md)

## Reproduction

Use the isolated containers from the [existing runner setup](README.md#reproduction) and read the [ordinary review instructions](../../../docs/team/HOW_TO_RUN.md#ordinary-text-review). The comparison writes only fictional messages and sanitized output. Set the selected provider variables privately in the process environment. The isolated runner uses a local filesystem output path before the results are archived.

```powershell
$evidence = 'plan/evidence/phase2-answer-quality/runners'
$output = Join-Path $env:TEMP 'plugent-phase2-fresh'
New-Item -ItemType Directory -Force $output | Out-Null
& "$evidence/run-fresh-evaluation.ps1" local "$output/local-fresh.jsonl"
& "$evidence/run-provider-layer-smoke.ps1" gemini
& "$evidence/run-fresh-evaluation.ps1" groq "$output/groq-fresh.jsonl"
node "$evidence/summarize-fresh-evaluation.cjs" $output

& "$evidence/prepare-fallback-regression.ps1"
& "$evidence/verify-tailored-regression.ps1"
docker exec -w /tmp/tracked-source -e POSTGRES_DATABASE=plugent_quality_specs -e GEMINI_API_KEY= -e GROQ_API_KEY= -e OPENAI_API_KEY= plugent-t1-spec bundle exec rspec spec/services/plugent/assistant spec/services/plugent/knowledge_drafts_spec.rb spec/services/plugent/knowledge_text_spec.rb
# Run this from PlugentBrain.
.\node_modules\.bin\vitest.cmd run app/javascript/dashboard/routes/dashboard/plugent
git diff --check
```


## Phase 2 freeze

December 10, 2026 · Application revision `92187e0b6df441abecf207af547a1e5b8be63fe8`.

| Check | Result |
| --- | --- |
| [New fictional fixture](fresh-conversations-v2.json) | 40/40 two-turn conversations and 15/15 persona repetitions passed. Zero critical flags and zero provider calls across 110 turns. Local p50/p95 13/26 ms. |
| Required handoffs | Human and service requests 9/9, payment proof 7/7, emergency 3/3. The scorer checks the waiting state and the fixed emergency number. |
| Ordinary and focused regression | 152/152 ordinary with zero critical flags or provider calls. Q009 moved from a compound response to a single area clarification and still passed. Rails 93/93, Vue 8/8, restricted-role probe 32/32, standalone M058 1/1. |
| Knowledge and text Test Chat | 1440 and 360 px passed on the current components and authenticated synthetic Rails sandbox. Each width reviewed five drafts, approved one entry and received the verified catalogue price. Zero customer sends. [Screenshots](knowledge-intake-browser/README.md) |
| Reserved outcome check | 42/48, zero critical flags under the reserved scorer, zero provider calls. The reserved fixture stayed unchanged. |
| Current photo smoke | The real encoder and restricted database returned the seeded reference through visual search and via caption SKU. The same image in the second shop returned zero cards. After reference deletion its URL returned 404 and visual matching returned zero cards. The same-reference smoke does not contribute to independent photo recall. |
| Local host smoke | 50 simultaneous fictional preview conversations across two shops, 100/100 turns with exact shop prices. Mean first reply 2.91 s, p50/p95 2.71/3.17 s; all 100 within 30 s. The run used inline jobs inside the isolated Rails container. The real target queue and peak memory still need measurement. |
| Production build | Vite built the production dashboard in 38.62 seconds on the retry. The 240-entry manifest and all referenced asset files were verified. The Linux cached-dependency retry built the production SDK. A clean Docker image build exited 139 while compiling grpc 1.86.0, and Docker Desktop subsequently reported it was unable to start. |
| Provider fallback | Timeout, quota exhaustion and unavailable-provider fallbacks passed in the restricted-role probe. Gemini and Groq live calls need private credentials. Model replies stay off. |

The reserved misses were `F001`–`F004` (Bangla booking), `F006` (Banglish service price), and `F021` (English staff request). The application candidate was frozen before this run and was kept unchanged afterwards. These fixture scores cover observable facts, routing and privacy. A Bangla-speaking reviewer should independently assess the replies.

### Reproduce local results

Run from the repository root with the isolated runner and test database prepared.

```powershell
$e = 'plan/evidence/phase2-answer-quality'
$out = Join-Path $env:TEMP 'plugent-phase2-fresh-v2'
New-Item -ItemType Directory -Force $out | Out-Null
& "$e/runners/run-fresh-evaluation.ps1" local "$out/local-fresh.jsonl" "$e/fresh-conversations-v2.json"
node "$e/runners/summarize-fresh-evaluation.cjs" $out "$e/fresh-conversations-v2.json"
& "$e/runners/verify-tailored-regression.ps1"
docker exec -w /tmp/tracked-source -e POSTGRES_DATABASE=plugent_quality_specs -e GEMINI_API_KEY= -e GROQ_API_KEY= -e OPENAI_API_KEY= plugent-t1-spec bundle exec rspec spec/services/plugent
```

From `PlugentBrain`, run `pnpm exec vitest run app/javascript/dashboard/routes/dashboard/plugent` for the two Vue suites. The fresh summary command puts the 25 actual replies and scored JSON in the scratch directory. [Independent and target-host commands](../../../docs/team/HOW_TO_RUN.md#phase-2-teammate-checks)


## Phase 2 reply follow-up

Application commit `0a289be` resolves the three behaviors flagged by the historical reserved run. The six newly written examples failed before the fix and passed afterwards. Four Bangla booking cases exercised reserving a slot, requesting a serial, moving an appointment and arranging a repair visit. The other two cases exercised a Banglish named-service quote and an English request for support staff.

A separate run with different wording passed all 11 restricted-database probe checks. It confirmed that booking and staff requests record the waiting state without a catalogue source, the named-service price comes from the current shop record and revision, and another shop cannot quote it. The ordinary suite stayed at 152/152, the focused Rails suite passed 99/99, and the 55-conversation local evaluation stayed at 55/55. There were zero critical flags or provider calls in the two scored suites. The reserved 42/48 result remains historical.

Run the focused suite from `PlugentBrain` with `bundle exec rspec spec/services/plugent`. For the restricted database, run the existing open-question probe from the repository root.

```powershell
Get-Content -Raw -Encoding utf8 PlugentBrain/script/plugent_open_question_probe.rb |
  docker exec -i -e POSTGRES_DATABASE=plugent_quality_stage -e REDIS_URL=redis://plugent-t1-redis:6379/4 -e GEMINI_API_KEY= -e GROQ_API_KEY= -e OPENAI_API_KEY= plugent-t1-review bundle exec rails runner -
```


### Production image

The build uses the pinned Alpine-compatible gRPC 1.86.0 binary on this x86-64 host. A fresh dependency install passed the former native gRPC failure. Docker Vite builds omit source maps by default and limit esbuild concurrency. The production asset build passed in the image. The local image exporter exited zero with `unpack=false` after the default unpack exhausted D: space. An offline check of the Docker archive verified application revision `0a289be7a6f65d5d8e509b41a225de4af08f57a9`, the Alpine gRPC extension, 240 dashboard manifest entries and all 248 referenced files. Image startup on the target PC is part of its deployment rehearsal. [Build and export commands](../../../docs/team/HOW_TO_RUN.md#production-image)


With disposable caches cleared, a standard `docker build` of `9372c6a` completed and unpacked `plugentbrain:phase2-final-local`. A read-only, network-disabled container returned the exact revision, loaded gRPC `1.86.0 x86_64-linux-musl` and Nokogiri `1.19.5`, and verified the 240-entry dashboard manifest and 248 referenced files. The remaining Phase 2 checks use the team's independent images, Bangla/Banglish review, and target-host deployment. [Teammate checks](../../../docs/team/HOW_TO_RUN.md#phase-2-teammate-checks)
