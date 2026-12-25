# Agentic cleanup verification

Revision 1 · Local offline migration record · 2026-12-25

The annotated local tag `archive/legacy-rag-verified` points to `ea0efcd`. Recover historical comparisons and old quality probes there. The following references map behavior that remains enforceable to executable checks. Paths are relative to `PlugentBrain/spec/services/plugent/assistant` unless marked otherwise. Line numbers refer to the migration revision.

## Coverage transferred before retirement

| Archived spec | Continuing assertions and active specs |
|---|---|
| interpreter_spec.rb | Malformed input and size bounds in preview_text_spec.rb:6. Proof, credentials and contact privacy in preview_input_spec.rb:25,34,43,51,61,70,86,94,150,161. Unknown actions and writes in agent/orchestrator_spec.rb:118,573. |
| grounded_reply_call_candidate_spec.rb | Publication changes in agent_runtime_spec.rb:182 and agent_e2e_spec.rb:307,493. Outage without execution in agent/orchestrator_spec.rb:197. Payment privacy in preview_input_spec.rb:34,94. |
| grounded_reply_call_tailored_spec.rb | Current prices and materials in agent_e2e_spec.rb:172,208. Timeouts and redaction in agent/orchestrator_spec.rb:186,197,250. No memory or handoff in agent_runtime_spec.rb:42,106 and tools/agent/option_b_scorecard_test.rb test_unverified_preview_cannot_create_handoff. |
| offline_responder_spec.rb | No dispatch when unconfigured or over budget in agent/orchestrator_spec.rb:197,236. Scoped policy, fees and incomplete totals in tools/business_tools_spec.rb:814,853 and agent_e2e_spec.rb:208. |
| model_contract_spec.rb and tailored_reply_spec.rb | Malformed tool input, final round, write refusal and untrusted output isolation in agent/orchestrator_spec.rb:118,339,356,562,573 and agent/universal_matrix_spec.rb. |
| claim_numbers_spec.rb | Typed monetary amounts in tools/business_tools_spec.rb:569,814. No parsing of generated prices into trusted state in agent_runtime_spec.rb:106. |
| agent/rag_turn_spec.rb | Read limits and context in agent/orchestrator_spec.rb:92,155,282,320,368,383. Public-only tenant projection in agent_e2e_spec.rb:254. Unknown stock and late options in tools/business_tools_spec.rb:631,653,908,947. |
| agent/recommendation_evaluator_spec.rb | Eligible budget, stock, order and same-row options in tools/business_tools_spec.rb:538,553,790,947. Language preference in agent/orchestrator_spec.rb:492. |
| agent/quote_request_spec.rb | Selected rows, quantities, rejected lines and competing destinations in tools/business_tools_spec.rb:758,790,814 and agent/orchestrator_spec.rb:501,514. Twelve cart permutations in tools/agent/option_b_scorecard_test.rb test_cart_summaries_identify_each_quoted_product. |
| agent/terminal_plan_spec.rb | Current publication and expiry in agent_runtime_spec.rb:182 and agent/orchestrator_spec.rb example “rejects expired knowledge”. Scoped stale replies in requests/api/v1/accounts/plugent/test_chat_replay_spec.rb. No trusted proposal in agent_runtime_spec.rb:106. |
| phase2_follow_up_spec.rb | Rate limits, human ownership, policy changes and correction fencing in requests/api/v1/accounts/plugent/test_chat_replay_spec.rb. Preview continuity and current publication in agent_runtime_spec.rb:125. Queued photo suppression in jobs/plugent/preview_turn_job_spec.rb. |

Model interpretation of quantity, tone, language and intent is unverified. Historical prose grammars, inferred buyer intent, automatic handoffs, offline seller answers and cart edits have no equivalent in this read-only path. The calculator verifies supplied inputs. It cannot tell whether the model interpreted a buyer correctly. Scripted results establish no conversational quality.

## Reproduction notes

The offline capture uses the historical fictional 15 plus 18 Bangladesh development cases, including 215 products. A disposable database, restricted role, deterministic field identifiers assigned at fixture creation, dummy credential and stubbed exchange isolate the serializer. The SHA-256 of the JSON array of 33 serialized first requests was `8305dfda3b226b50f8c117eb05a4ccb2d7635e170fe5b9669cd74c6e664db171`. Original local fixtures and captures remain outside Git. The Pass 6 engine manifest describes the original working files before Git line-ending normalization. It is not a checksum of the cleaned tree.

## Photo retirement

The archived photo_matches_spec.rb and photo_encoder_spec.rb covered a matcher that no longer runs. The stronger input boundary is in preview_turns_spec.rb:124, requests/api/v1/accounts/plugent/test_chat_replay_spec.rb:341 and jobs/plugent/preview_turn_job_spec.rb:103. These reject new uploads even after setup, block admission before Redis and suppress queued images without dispatch. TestChat.spec.js covers the text-only interface. The archived photo_colour_hint_spec.rb, photo_palette_spec.rb and photo_warm_hue_spec.rb tested colour algorithms exclusively. Merchant catalogue images retain independent request coverage. No stored media or queue entries were removed.

## Local results

The initial inventory contained 140 paths (91 modified, 49 untracked). The checkpoint includes 136. Three unrelated showcase artifacts were left in place and excluded only in this checkout. Python bytecode is ignored. The original 113 manifest hashes matched before staging. Git normalizes line endings. No original replay logs, profiles or Docker volumes were removed.

The deletion batches were evaluated as sets. The reference checks covered PlugentBrain, ops, scripts and tools, including the four retired environment variables. Historical hash manifests, unrelated generic names and references internal to the same deletion set were distinguished from incoming live callers. Prospective trees omitted each entire batch during Rails eager loading and offline capture. One generic detail schema lost the legacy variant_query parameter. The Agentic detail schema, serializer baseline and calculator arithmetic were preserved.

| Local check | Rails examples / failures / pending | Vitest passed | Ruby assertions | Node passed |
|---|---:|---:|---:|---:|
| Checkpoint | 839 / 0 / 6 | 119 | 487 | 6 |
| Shared dependencies | 842 / 0 / 6 | 119 | 487 | 6 |
| Sole pipeline | 655 / 0 / 1 | 119 | 539 | 6 |
| Legacy removal | 482 / 0 / 1 | 119 | 539 | 6 |
| Text only | 460 / 0 / 1 | 113 | 539 | 6 |
| Setup candidate, full local launcher | 592 / 0 / 6 | 113 | 539 | 7 |

Intermediate focused runs mounted current source over cached dependencies. The broader launcher includes inherited account and messaging specs. Five inherited MFA cases and the opt-in live smoke were pending in the broader run. The narrowed runs omit the inherited cases. Earlier failures included a frozen string in a new spec, obsolete multi-mode expectations, private span handling and a Docker EOF. The table reports passing reruns. The local launcher is a regression subset of the upstream application.

| Measurement | Before | After |
|---|---:|---:|
| Assistant Ruby files | 113 | 75 |
| Assistant Ruby lines | 14,526 | 7,783 |
| Full local Rails suite time | 178.8 s | 116.73 s |
| Vitest duration | 9.44 s | 6.20 s |
| Local production image bytes | 1,694,301,515 | 1,693,982,636 |

The older image predates the checkpoint. Timings include different test counts and cache conditions. No controlled speedup is implied. No pre-cleanup startup baseline was collected. A fresh local checkout built production assets using cached dependencies. Its first launcher process exited abnormally after service startup. An independent health check passed and a repeat start exited successfully in about 21 seconds. Resume took about 12 seconds by log timestamps. Compose stopped the publisher before PostgreSQL. The resumed publisher reported healthy with zero restarts.

Two fictional Owners registered through the API, confirmed through local Mailpit and signed in. The second shop received 404 for the first catalogue. Visible changes required explicit confirmation. The first Owner submitted publication requests before and after resume. Both completed. In headless Edge the Test Chat composer fit 1366 and 390 CSS pixel widths in English and Bangla with no file input or horizontal document overflow. A desktop English request and a narrow Bangla request returned localized provider_unconfigured fallbacks. No live generation was attempted.

An empty-cache PC installation, full graphical registration, backup restoration, live provider operation, independent holdouts and every inherited upstream test remain outside these measurements.

A second isolated checkout with fresh volumes completed start and check successfully in approximately 52 seconds with cached layers. Both fresh setups emitted an early missing installation_configs diagnostic before database preparation. Startup ultimately created the table and the isolated services passed health checks. Both verification stacks were stopped.
