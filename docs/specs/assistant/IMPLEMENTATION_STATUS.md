# Assistant implementation execution status

**Started:** 2026-12-21 (Asia/Dhaka). **State:** in progress; no complete S01–S07 slice is locally verified yet. Code commit `1d40d8d` records the first tested change. Schema commit `ff9595b` adds the Owner transcript projection. Recording, failure classification and bounded full-source work continue below; no complete transformation gate has passed.

## Checkout and preserved inputs

- Active implementation checkout: `/home/naiminator/Codebase/Plugent`, branch `naim/beta-planning-implementation`, starting revision `de413c139a11702ae075d02acfe012ed3a3032f3`, based on `6b61d8e3bd79e08b7e242fac7792f9a572a75864` (`origin/dev-next`, fetched 2026-12-21). The user explicitly chose this branch on 2026-12-21, overriding the master prompt's feature-branch default.
- An initial separate worktree was created before that branch instruction. It contained a copy of the reviewed planning documents and this initial ledger; no application code was changed there. Subsequent implementation is on the user-selected branch. Existing `.vscode/settings.json` remains untouched.
- First code commit: `1d40d8d` (`fix(assistant): keep provider failures out of owner referrals`). It includes the S01 timeout fix, S07 prompt/usage changes, S05 metadata parser and adjacent tests/measurement. No push or PR was created.
- Applicable repository instruction: root `AGENTS.md`. Core is `PlugentBrain`; work is fictional and offline. No push, deployment, live provider call, external message or photo matching is authorized.
- The selected checkout's local Docker stack is running in the default offline Compose profile. `node scripts/local.cjs check` passed. Sidekiq has only the internal `plugent_local_d43d2f2a04e4_default` network; the running image still reports source `6b61d8e` before a rebuild. A read-only database check found zero accounts. An initial preview-turn table query failed because `plugent.preview_turns` does not exist; use the actual schema before any test data creation. No existing user rows were changed.

## Active slice

Slice 0: inspect S01 and S07 current paths, freeze fictional cases and establish a measured protected-preview baseline. Then implement the first source-backed blocker. Contracts remain the existing B21 `full`/`protected` wire mapping and server-owned identity/evidence/accepted-turn checks. Candidate flags default off.

### Work and evidence

| Check | Revision / command | Actual result | Limit |
|---|---|---|---|
| Repository and remote inspection | `git status`, `git branch`, `git fetch origin dev-next`, `git merge-base` | Clean planning source at `de413c1`; fetched `dev-next` at `6b61d8e`; user selected the original planning branch for implementation | No code behavior proof |
| Applicable instructions and source map | Read root `AGENTS.md`, master prompt, shared contracts, S01/S07, roadmap/system, architecture/foundation and current prompt/orchestrator/terminal paths | Current `PromptBuilder` places shop name before stable rules; `ToolProjection` removes only internal metadata and raw stock. Existing protected TerminalPlan accepts refs and has uncertainty fallback. | Source inspection only |
| S07 prompt baseline | `docker run --rm --network none ... plugent-test:5c3428b1a86d bundle exec rails runner /tools/agent/prompt_measure.rb` | Script exit 0. Serialized system prompt: en 5,549 B, bn 5,549 B, banglish 5,555 B; seven tool definitions including `report_uncertainty`: 3,351 B; two-message request envelope: 9,178/9,189/9,190 B. Fictional shop and `AB-1` price question. | Byte counts, **not tokens**; no compatible local tokenizer found, no provider usage, no tool results or auxiliary attempts. Initial measurement omitted the terminal tool and was corrected before comparison. |
| Existing protected-control regression | `node scripts/local.cjs test` in the initial isolated worktree, app source `6b61d8e` | Exit 0: 657 RSpec examples, 0 failures, 6 pending (5 MFA unavailable, 1 opt-in live smoke); 94 Vue tests passed; Option B 29 runs/487 assertions passed. | Same application source as selected branch before edits; this does not test the new code. |
| S01-10 first blocker | New scripted `orchestrator_spec.rb` case against unmodified app image | Exit 1: expected temporary retry, received “Could you check with the shop owner directly?” after `provider_timeout`. The first standalone attempt could not load `rails_helper` because no DB was present; reran on a disposable PostgreSQL/Redis network and observed the behavioral failure. | One scripted English timeout; no live provider. |
| S01-10 fix | `orchestrator.rb`, `terminal_plan.rb`, focused RSpec and Test Chat Vue | Timeout without verified facts now returns localized temporary retry; current verified quote recovery remains before fallback. Focused S01-10: 1/1 passed. Orchestrator/TerminalPlan: 97/97 passed after starting disposable Redis (an earlier run had one environment-only limiter failure without Redis). Test Chat: 22/22 passed. | English, Bangla and Banglish wording is unit tested; no browser or customer channel result yet. |
| S01-03 existing recommendation control | `recommendation_evaluator_spec.rb -e S01-03`, three fictional detail payloads shaped as public products, no buyer budget | Exit 0: 1 example, 0 failures. Current evidence layer emits three eligible recommendation refs and a grounded shortlist without asking for a budget. | Does not prove B09 publication, ten-product retrieval, model-led shortlist wording, full Owner Test Chat turn or offline three-language quality. |
| S07 stable prompt prefix | `prompt_builder.rb`, `prompt_builder_spec.rb`, same `prompt_measure.rb` fixture | Candidate system prompt: 5,471/5,471/5,477 B; seven tool definitions unchanged at 3,351 B; request envelope 9,100/9,111/9,112 B. Reduction: 78 serialized bytes for each fixture. PromptBuilder/AgentRuntime: 16/16 examples passed. | Logical token, cache discount and fluency impact remain unknown. The reduced bytes come from merging one repeated correction sentence; stable prefix is checked across fictional shops/languages. |
| Selected-branch combined regression | `node scripts/local.cjs test --reuse-test-image plugent-test:5c3428b1a86d`, disposable Compose data | Exit 0: 660 RSpec examples, 0 failures, 6 pending; 94 Vue tests passed; Option B scorecard 29 runs/487 assertions passed. | Run preceded S05 parser edit; focused provider contract tests follow below. The 6 pending are five MFA cases without MFA setup and the opt-in live Groq smoke. |
| Combined regression after S05 | Same command, rebuilt disposable image after parser edit | Exit 0: 661 RSpec examples, 0 failures, 6 pending; 94 Vue tests passed; Option B scorecard 29 runs/487 assertions passed. | Run started before S07 trace and S01-03 fixture edits; focused affected checks follow below. |
| S05-05 provider metadata | `openai_compatible.rb`, `provider_contract_spec.rb`; focused RSpec in disposable PostgreSQL/Redis | First run: 14 examples, 1 failure because the Groq inherited parser's exact usage assertion lacked the new nullable field. Assertion updated; rerun: 14 examples, 0 failures. Valid 15/40 cached input is retained; missing, negative, out-of-range, string and malformed details become `nil`. | No real provider cache hit, discount, or billable-cost change. Existing spend ledger still charges all input tokens; response cache and other S05 cases are pending. |
| S07-08 missing usage | `turn_trace.rb`, `turn_trace_spec.rb`; focused RSpec in disposable PostgreSQL/Redis | Exit 0: 2 examples, 0 failures. Known 40/10/2 usage remains visible; a failed attempt or missing output count makes whole-turn usage `nil`, while attempted call count still increments. | This is an unknown-total marker, not estimated tokens or a complete per-attempt cost ledger. |
| Post-suite affected regression | Focused RSpec for TurnTrace, RecommendationEvaluator, Orchestrator and AgentRuntime against second combined image with current trace/fixture mounted | Exit 0: 59 examples, 0 failures. | The combined suite has not been repeated after these two small changes; affected paths have focused proof. |
| Disposable test cleanup | `docker stop plugent-s01-fictional-pg plugent-s01-fictional-redis && docker network rm plugent-s01-fictional` | Exit 0; the isolated fictional PostgreSQL/Redis containers and network were removed. `scripts/local.cjs test` also removed its own temporary volumes. | The original checkout's existing local stack was not stopped or modified. |
| Preflight unit tests | `python3 tools/preflight/test_preflight.py` | Exit 0: 14 tests passed. | This tests preflight logic, not a live deployment or a release sign-off. |
| Persistent local-stack inspection | `node scripts/local.cjs check`, container network/image inspection, read-only account count | Health exit 0; worker has only internal network; image is old `6b61d8e`; account count is zero. | The local stack has not yet been rebuilt with commit `1d40d8d`, and no UI/DB acceptance message has been stored. |
| Offline local rebuild | `node scripts/local.cjs start` after commits `1d40d8d`, `b44bd7c` | Exit 0; migrations and restricted grants applied, Rails/Sidekiq restarted, health check passed on loopback port 3310. | This rebuild preceded the new S02 transcript code; no Owner account or acceptance message exists yet. |
| First S02 transcript regression | `node scripts/local.cjs test`, image from dirty source before the follow-up fixes | Exit 1: 667 RSpec examples, 4 failures, 6 pending. One job case missed `KnowledgeGapCapture` because recording opened a nested shop transaction under evidence admission; two new spec cases failed because lazy test users were instantiated during cleanup after account destruction; one new RLS assertion used the privileged migrator identity. Vue and Option B stages did not run after RSpec failure. | Code refactored to record after evidence admission, fixture setup made eager, and RLS moved to an explicit restricted-role test. These fixes still require rerun. |

## Continued execution on the selected branch

The user reconfirmed `naim/beta-planning-implementation`. `git fetch origin dev-next` still resolves to `6b61d8e3bd79e08b7e242fac7792f9a572a75864`; no branch switch or reset occurred. All initial dirty recording files were preserved and reviewed. The attached sales-resilience prompt is being reconciled in [Sales resilience](SALES_RESILIENCE.md); it does not authorize live notification traffic.

| Check | Actual result | Limit |
|---|---|---|
| Graphify `extract PlugentBrain/app/services/plugent --code-only --max-workers 2 --no-cluster --out /tmp/plugent-assistant-graph` | Exit 0; 120 code files, 1,540 nodes, 3,131 edges; recording node inspected | AST only, no LLM/API call; output is temporary |
| Continued combined run: `node scripts/local.cjs test --reuse-test-image plugent-test:d43d2f2a04e4` | Exit 1; 671 examples, 2 failures, 6 pending. New S07 router-retry usage test reproduced false known totals. Existing F1 job example attempted recording inside its transactional unit fixture. Vue/Option B did not run | Failure artifact `/tmp/plugent-s02-regression.log`; image preceded later fixes |
| Focused recording, job, fallback, trace and orchestrator RSpec | Initial 97 examples: 1 F1 fixture failure; fixed by isolating the new recording side effect in job unit tests. Request specs keep real top-level shop transactions. Rerun: 97 examples, 0 failures | `/tmp/plugent-focused-after.log`; no customer-channel send |
| Expanded diagnostics/byte accounting affected checks | 101 examples, 0 failures | `/tmp/plugent-schema-focused.log`; this run's following restore command initially failed |
| Owner Test Chat Vue | 25 tests, 0 failures, including refresh, late-history merge and no historical-handoff resume | `/tmp/plugent-transcript-vue.log`; component proof, browser still pending |
| Transcript schema probe: `bundle exec rails runner /tools/agent/preview_transcript_schema_probe.rb` in an internal disposable network | Upgrade creates forced RLS; restricted cross-owner/cross-shop denial; runtime UPDATE/DELETE denied; row/policy survive dump/restore; destructive down rejected. All five checks passed | Minimal disposable parent schema. First restore failed on newer pg_dump's PG17+ `transaction_timeout` setting against PG16; probe removes that session-only setting for PG16. Full application fresh-load/publication grants use regression suite. No separately assigned external schema reviewer has signed off |
| S01-07 first blocker | Existing protected policy facts rejected a complete body when separately published conditions/exceptions were not repeated inside it | New TerminalPlan regression failed before change; qualifiers are now included explicitly and bound to their source fields; the 167-example affected run passed |
| S03-04 first blocker | Existing search clipped bodies at 800 characters and rejected `full_body` as an unknown argument | Initial focused command also missed `/ops` mount; corrected harness then reproduced `unexpected_argument`. Opt-in bounded full-body read added; the 167-example affected run passed |

All execution uses fictional data. The transcript is a best-effort projection after the winning Redis acceptance, with an Owner-only read endpoint and fresh policy/evidence checks. It is **not** a durable accepted-cart writer, transport outbox, external handoff or notification receipt. Crash between Redis acceptance and PostgreSQL recording can omit a transcript row. Rollback disables recording, retains schema/data and does not restore sessions from historical rows.


| Continued check | Actual result | Limit |
|---|---|---|
| Combined offline regression at `b174964` plus synchronized UI | Exit 0: 718 RSpec examples, 0 failures, 6 pending; 97 Vue tests passed; Option B 29 runs/487 assertions, 0 failures/errors/skips | 6 pending are 5 MFA setup cases and 1 opt-in live smoke. `/tmp/plugent-combined-current.log`. Subsequent small lint refactors use the affected run below |
| Post-lint affected checks | Exit 0: 183 examples, 0 failures; schema probe again passed all 5 checks; 270 paired scripted failure runs completed | `/tmp/plugent-final-focused.log`. Corpus SHA `47f58d4cb4e07ec008dcedc2662d170630b9a5d77a9befb878b90826a4100cc9`. [Versioned result](evidence/2026-12-21/failure-comparison.json) pins affected source hashes. 240 attempted scripted calls, 30 safety-preempted runs; no provider API call |
| Token baseline/comparison | Each attempted serialized request, repeated tool/schema sections and successful response contracts are byte-counted. Failed router auxiliaries make aggregate usage unknown; fixed counters exclude prose | Tokenizer-compatible counts, paid/cache cost, seller-answer utility, live latency and multilingual fluency remain unmeasured. This failure corpus establishes no token-savings percentage |
| Preflight | `python3 tools/preflight/test_preflight.py`: exit 0, 14 tests | No deployment proof |
| Ruby lint | Initial changed-path run: 68 offenses; same pre-change paths at `b44bd7c`: 50 existing offenses. Refactored new accounting/policy/recording code. Six new/small changed classes/helpers: 0 offenses | Whole touched-path lint still fails on existing long/complex orchestrator, quote, evidence and tool/job code. Do not report repository lint clean |
| JS lint | First run found one new test-helper declaration-order error and six existing raw-text translation warnings | Helper-order error fixed; rerun pending |

## Complex single-chat sales journeys (user scope refinement)

The user requested complex multiple-message sales conversations. Commit `3c6f5e2` adds [eleven mapped development journeys](../../../tools/agent/sales_conversation_cases.json) and [executed per-turn results](evidence/2026-12-21/sales-conversations.json): 48 buyer messages, one signed session per journey, authenticated API requests, actual PostgreSQL publication, Redis acceptance, preview jobs and current calculator/tools. Only the provider is scripted. Rate-window expiry between buyer batches is explicit fixture setup; runtime limits are unchanged. These are state/evidence checks, not live model fluency scores.

| Journey | Messages | Exercised behavior |
|---|---:|---|
| SALES-J01 | 10 | Display two products, choose second, Bangla reference, quantity and area corrections, add a different product, timeout and current re-quote |
| SALES-J02 | 2 | Reject first product facts after buyer selected the second displayed product |
| SALES-J03 | 5 | L to XL with colour preserved; reject insufficient stock without overwriting accepted quantity |
| SALES-J04 | 4 | Unknown new SKU suspends obsolete selection; current publication resolves later stock follow-up |
| SALES-J05 | 5 | Explicit human pause, exact resume, stop-shopping and no stale selection reuse |
| SALES-J06 | 4 | Competing destinations stay unresolved; useful subtotal preserves pending location; one final area resolves it |
| SALES-J07 | 4 | Accepted budget constrains later recommendation; explicit new budget replaces it; delivery/quantity excluded from item-price fit |
| SALES-J08 | 3 | Owner edits price during generation; stale proposal rejected; old replay cannot erase newer accepted cart |
| SALES-J09 | 4 | Correct calculator arithmetic for the wrong selected product must still fail |
| SALES-J10 | 4 | Explicit new SKU during outage suspends prior cart references without replacing accepted lines; fresh offline lookup later resolves it |
| SALES-J11 | 3 | Wrong material on “What is it made of?” rejected; correct selected-product material still answers |

Actual first blockers and fixes:

- J01 initially rejected an explicit add-on because it compared the added quantity to the entire cart. Validation now preserves each saved tuple/count and binds the one explicit added/incremented line. A later negative case caught an otherwise valid wrong colour/size on the added product; new variant options must be buyer-bound or previously accepted.
- J02 and J11 initially **accepted wrong-product material** from valid published details. Winning displayed order is now separate from undisplayed search candidates; ordinals bind to that order, and bounded pronoun/short follow-ups bind to the accepted subject.
- J04 exposed stale selected-product reuse after an unresolved explicit switch. Completed uncertainty/retry may retain one explicit buyer SKU as unverified intent and move prior lines to `suspended_cart`. An outage alone changes no cart. No proposed replacement line is accepted; stale/cancelled/superseded jobs remain fenced.
- J06 exposed retention of obsolete Sylhet after competing areas. Ambiguity clears that locality, while a verified subtotal retains the pending buyer question.
- J07 exposed an over-budget recommendation ignoring an accepted prior budget; inherited budget now constrains eligibility with explicit item-price scope.
- J09 accepted a calculator quote for the wrong pronoun subject; subject binding now rejects it independently of arithmetic.
- Early fixture cleanup missed restricted catalogue children. One variant fixture assumed unrequested prefetch and one resume fixture expected 200 instead of existing 204; those fixtures were corrected. The stronger fresh-quantity guard exposed an F3 fixture that assumed quantity one without accepted buyer quantity. It now seeds “One Black L” and quantity one. Its valid “na XL Sylhet” correction also exposed a missing Banglish correction token; that path was restored without allowing fresh invented quantities.
- One early J10 inline-job run observed `queued`; isolated J10 and subsequent full affected runs passed without a runtime queue change. This is an observed transient, not a diagnosed queue fix.

| Check | Actual result | Evidence and limit |
|---|---|---|
| First two flows and controls | 94 examples, 0 failures | Following real add-on and wrong-ordinal failures |
| Five expanded flows and controls | 42 examples, 0 failures | `/tmp/plugent-sales-continuity-after.log`; following three fixture/subject failures |
| Nine flows and controls | 80 examples, 0 failures | `/tmp/plugent-sales-nine-restored.log`; restored `Oak_77` and `R9` positive controls |
| Ten flows and affected controls | 146 examples, 0 failures | `/tmp/plugent-sales-final-focused.log`; preceded pronoun counterexample |
| J11 before fix | 1 example, 1 failure; asserted Cotton for the previously selected Reed product | `/tmp/plugent-sales-pronoun-before.log` |
| All eleven flows and affected controls | 147 examples, 0 failures | `/tmp/plugent-sales-verified.log`; [48-turn artifact](evidence/2026-12-21/sales-conversations.json) pins corpus, test and affected source hashes; no prose or credentials in result metadata |
| Failure comparison rerun | 270 scripted control/candidate runs; 240 attempted calls and 30 safety-preempted runs | [Pinned result](evidence/2026-12-21/failure-comparison.json); tokens/cost/real latency unknown |
| New displayed-choice/pending-subject helper lint | 2 files, 0 offenses | `/tmp/plugent-sales-helper-lint.log`; broader long/complex touched-path lint remains failing |
| Preflight rerun | 14 tests, 0 failures | `python3 tools/preflight/test_preflight.py` |

Combined regression and live authorized proof follow below. Persistent accepted cart after Redis loss, complete multilingual strata and real customer channels remain open gates.

## Open gates and next action

- Combined offline regression and focused post-suite checks passed as above. Remaining S01–S07/OPS gates are still open; passing legacy regression is not transformation completion.
- Materialize and run the remaining S01 controls: S01-03 currently has evidence-layer proof only, S01-10 has a full orchestrator regression, and S01-01…02/04…09/11…18 still need explicit case-to-test mapping. S07-08 and S07-10 have narrow tests; the complete token/cost corpus is pending.
- Measure model/tool attempts and obtain a compatible tokenizer if available. Provider usage, cache savings and pricing remain unknown offline.
- Owner Test Chat recording/history is implemented in commits `ff9595b`/`ec61108`, with actual request/component/schema proof above. It remains a projection after Redis acceptance, with the documented crash window and no durable cart recovery. The local offline rebuild and fictional Owner/Platform browser checks continue; their results must be appended before claiming visible local proof. Existing local data was preserved.
- Required final gates still include all S01–S07/OPS case fixtures, paired utility/token/cost comparison, any new schema fresh/upgrade/grants/restore proof, local Owner/API/browser journeys and rollback. The focused and combined checks above passed for the narrow changes only; no full slice or customer-readiness gate is passed.


### Actual live-provider authorization

After seeing `Safe fallback used (provider_unconfigured)` in the offline demo, the user explicitly instructed: “api key diye properly test koro naile bujba kmne bhai.” This authorizes bounded private fictional provider verification, not customer channels, public exposure or deployment. Before activation the existing private Torve profile was present with a nonempty key, `laguna-xs-2-1`, API root `https://api.torveai.com/v1`, zero configured input/output rates and a positive ৳1 daily ledger cap. The running worker had no profile mount and only its internal network; no bad-key conclusion was justified.

The [provider model page](https://torveai.com/all-api-models/model/laguna-xs-2-1) currently lists this model as free with tool calling and a 1,024-output-token limit. This is source information, not an invoice or measured cost. A zero-rate money cap is not a token quota. Keep the existing call/turn/tool limits and bound the operator-run demo to six buyer turns and eighteen provider attempts; stop further operator calls on quota/auth failure. Keep keys in the private worker mount and record actual successful/failed attempts and usage. Activation and live outcomes are pending below; scripted corpus results must remain separate.
