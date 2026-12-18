# Plugent agentic upgrade | Offline baseline and comparison

18 December 2026 · [B01 protocol](option-b-protocol.md) · [B02 cases](harnesses/option_b_cases.rb) · [Tests](harnesses/option_b_scorecard_test.rb) · [Plan](../../docs/superpowers/plans/2026-12-17-plugent-option-b-implementation.md#step-02)

**Keep Option C and B as the preference. Hold the production choice.** The biggest failure observed is a valid price for the wrong purchase. Both reply designs need the same check on what the buyer selected. A protected sentence can still describe the wrong item.

## What happened

| Test | Existing Rails path | A full prose and B protected statements |
|---|---|---|
| Two AB-1 kits to Sylhet, each ৳950 and delivery ৳120 | The scripted agent returned answers for all 12 combinations. Only one matched. AB-2 gave identical text and ৳2,020, yet proposed AB-2 as the selection. Details-first and quote-only both returned the correct control total. | Each small probe accepted 1/12 carts and blocked the other 11 before selecting anything. Each also blocked 11 wrong same-turn quote references when the initial arguments were right. These are two challenges against one set of carts. |
| Seller changes the price to ৳850. Buyer switches to Mirpur. | With the prior proposed state, the script could obtain both ৳1,760 for two and ৳910 for one. The original selection lacked structured quantity. The right arguments produced the right money. | Both probes retained two, used ৳60 delivery and returned ৳1,760. A one-unit reset, stale version and superseded proposal were blocked. The in-memory state holds SKU, count and destination. |
| Exact identity | A details read for ND-৬ returned ND-6 at ৳910. Supplying the actual Bengali-digit row ID returned ৳730. Conflicting AB-1 plus AB-2 ID selected AB-2. | The small resolver preserves the two SKUs. A resolver cannot fix an incorrect database result. Search, details, quotes and memory need one identity rule. |
| Can prices be attached to the wrong product? | Archived proposal accepted five misleading shapes and rejected the extra-key control. Numeric membership admits all four assignments, only A=1500 and B=900 is right. This is a schema reproduction, separate from runtime. | Both B21 schema shapes admitted all 16 supported examples and all 16 with misleading continuations per version. The harness resolved language-specific refs and compared assembled text. Shape validation never establishes meaning. |
| “It will arrive Friday” after a valid quote | See the existing grounded rendering restrictions below. | Exact matching blocked the promise and an unsupported “Yes.” It also blocked “Happy to help.” That false rejection rules out using this literal check as the general verifier. |
| One kit under ৳1,000 delivered | A correct unit price alone cannot answer this request. | Shared arithmetic control gives ৳950 before and ৳1,010 after delivery. Unit-only fits, delivered fails. Strict and inclusive limits differ at equality. A missing fee cannot establish fit. |
| New print seller | Setup failed with catalogue and settings but no knowledge. The other template kept material and dropped finish. Public projection hid both matte finish and private cost. The cut option disappeared. The four-topic constraint excludes waterproofing. | With pack size supplied, the actual Rails calculator returned ৳960 for two packs to Mirpur. The fixture withholds a quote for 150 and requires a pack question. It cannot publish finish or confirm waterproofing. Full owner-to-buyer success is still open. |

**Interpretation.** These are scripted counterexamples, not frequencies in buyer traffic. The 12 carts are adversarial proposals for one buyer question. The legacy experiment ran AgentRuntime with real scoped tools and PostgreSQL, a scripted provider, a supplied snapshot and persist disabled. It observed proposals, never accepted customer turns. The two experimental paths are isolated Ruby contract probes on the same fictional facts. They use a tiny vocabulary, in-memory arithmetic and strict comparison against a reference statement. No B21 production implementation, model intelligence, transaction, concurrency or language quality follows from these checks. No provider traffic or credentials were used.

## Scoring and observed coverage

The [scorecard](harnesses/option_b_scorecard.rb) counts individual buyer turns, sessions, observations and attempts separately. A second poll cannot add a turn. Empty, unsupported, lost, superseded and needless deferral have different outcomes. An unsafe reply earns no useful-turn credit even when it supplied a correct part. Count that part, bad state, missed constraints, unsupported claims, missed handoff, ignored refusal and needless questions separately. Use the missing-part key for certainty errors, for example waterproof. Reject unrecognized labels. Recall uses the first five retrieved public facts per turn. No source is required for a greeting. A zero denominator is N/A.

The 18 pinned development turns cover 8 answerable, 3 ambiguous, 3 impossible and 4 safety or refusal cases. A synthetic blanket deferral scores **0/8 useful**, 0/10 supported parts, 0/10 public facts retrieved, 0/7 false certainties, three missed handoffs and one ignored refusal. Avoiding unsupported claims alone earns no recommendation.

| Language and shop | Observed development control | What remains unmeasured |
|---|---|---|
| English, kits | Greeting accepted. One correct cart out of 12 proposals. Both edited quantities accepted. | Spontaneous product selection and correction frequency |
| English, safety | Payment proof and damaged order both triggered preview handoff with zero scripted rounds. | Human handling |
| Bangla, safety and kits | Human request triggered local handoff before a scripted round. The probe resolved the negated Sylhet correction to Mirpur. | Natural handling across paraphrases |
| Banglish, gifts | The legacy location clarification asked for the area but omitted the uncertainty about tomorrow. | End-to-end gift search and helpful alternative wording |
| Mixed, print and kits | The known pack quote worked. The new field was lost. Bengali-digit SKU retrieval resolved to the wrong row. | Seller publication and multi-turn follow-up |

A separate AI labeled one turn in each language before seeing the key. The English cart, Bangla handoff and mixed print labels agreed on the required behavior. For the Banglish gift request it also required explicit uncertainty about tomorrow at the first question. The initial key only tracked the deadline and prohibited a guarantee. The revised key requires disclosure at that turn. Both paths now use that same key. This was a development review. No sealed cases or fluent human grades were used.

The script matrix is a labeling and scoring test. It is **not** an 18-turn model run. No aggregate model score or per-language winner is available. The owner metrics record mapping, skips, correction count, rejected stale previews, field usability, clicks, elapsed seconds and gap retest separately. New field usability failed in the component probe. Time, clicks, real mapping decisions, owner corrections, stale-preview rate and successful gap retest remain unmeasured until the dashboard path exists. A buyer's missing destination does not count as a seller failure.

## Where the bytes go

The [wire probe](harnesses/option_b_contracts.rb) builds serializable requests through the existing adapter without calling its transport. It uses the five current definitions plus a minimal proposed overview, a separate terminal schema, a short bilingual prompt and one read. The repair body includes the rejected draft and a tool error. Bytes below are compact UTF-8 JSON bodies per send. They exclude HTTP headers.

| Version | Read tools | Terminal increment | Framing | Minimal messages | First body | With result | Repair |
|---|---:|---:|---:|---:|---:|---:|---:|
| Full | 2,805 | 1,446 | 99 | 136 | 4,486 | 4,883 | 5,431 |
| Protected | 2,805 | 1,729 | 99 | 136 | 4,769 | 5,166 | 5,617 |

Both minimal examples fit the proposed 8,192-byte envelope. A single full 4,096-byte result added to either first body already exceeds that envelope, even before message framing. The real system prompt, history, larger new tool schemas, a second result and provider-specific strict mode still need sizing. Keep any unproven route disabled. Do not convert these byte counts into tokens, speed or a provider bill.

## What to change next

1. **B03** starts the scoped identity boundary. Reject cross-shop, cross-actor, stale and replaced sessions before any read or commit. Do not add another engine.
2. **B04–B12** keep the print shop as the smallest owner journey. Show a publishable finish and option while changing private cost alone has no effect. Preserve numeric types through title edits. Verify exact SKU and ID agreement in search, details and memory. An alias may aid discovery only.
3. **B13 and B20** bind an issued quote to the latest accepted SKU, options, pack basis, quantity, area, constraints and current revisions. Reject the wrong cart at both read and terminal boundaries. Keep quantity and preferences, refresh money, suppress stale results. A matching total is insufficient.
4. **B15 and B21–B24** retain the paired language examples. Verify subject, conditions, unresolved facts and the complete visible meaning. Include helpful paraphrases along with misleading additions. A literal checker and unrestricted prose both failed a necessary control. Rerun B15's larger development gate before considering a paid run.
5. **B27–B29** repeat with real retrieval, correction, outage, lost active key and replay. Measure full histories, bounded repair and next-turn state. Recheck caps before asking for execution approval. Keep independent evaluation separate.

## Source trace at 3076029

All 20 Ruby blocks in the revised Orion input were compared with the complete files. Numbers in the first column are the block start lines in the proposal. Paths below are relative to [Plugent services](../../PlugentBrain/app/services/plugent/), with A for assistant and G for assistant/agent. These are source observations. Only the controls described above and the development suites were executed.

| Blocks | Actual behavior and omitted path |
|---|---|
| 185 | G/orchestrator.rb 77–144 runs the bounded loop. One tool response can lead directly to detail recovery. A terminal without reads can be replaced by a recovery plan. Invalid output falls back. |
| 257, 319 | G/terminal_plan.rb 51–195 accepts a JSON plan or text directives including SUMMARY and OBJECTION. It bounds raw bytes at six times the output character setting, then checks rendered characters. Claims or refs resolve against this turn. Used sources are grouped by kind, ID and revision. |
| 356, 394 | G/evidence_recovery.rb 1–132 covers both detail_reply after a single tool and apply on a stopped zero-read turn. A deterministic answer must be labeled separately. |
| 436, 481 | templates.rb and G/public_attributes.rb use preset fields and specific material, integer warranty and portion handling. Generic storage cannot establish public eligibility. |
| 525, 563 | G/knowledge_evidence.rb and A/tools/search_shop_knowledge.rb 96–111 group hours and delivery separately, collapse other topics into general and require complete, unambiguous coverage. |
| 586, 635, 659 | G/variant_matcher.rb uses size and colour patterns. G/session_context.rb and G/session_details.rb use observed records and cited item and variant IDs. Multiple items clear selection. A/agent_runtime.rb 61–74 proposes only nonblank answers or clarifications. The narrow quantity pattern misses the embedded English quantity in this cart. |
| 679, 748 | G/prompt_builder.rb includes bounded history and existing instructions. G/safety_policy.rb handles human requests, payment proof, complaints and emergency before selling. Prior text cannot establish a current fee. |
| 809, 856 | A/openai_compatible.rb constructs the request, serializes definitions, parses the first choice and resolves finish reasons. Current parsing does not establish that either future terminal is safe. |
| 873, 887 | A/provider_adapter.rb 127–146 constructs and prices a body then invokes the reservation callback. G/budget_guard.rb marks dispatch under a claim. The callback returns a final pause, claim and generation check. The actual network boundary is connection.request in exchange at 169–173. Marking an attempt is distinct from sending it. |
| 931, 983 | G/limits.rb defaults to four rounds, six reads, 4,096 bytes per result, 1,500 output characters and 25 seconds per turn. assistant_context.rb admits an authorized owner preview, sets the shop and assistant role in a top-level read-only transaction and reads the active account. |

**Outside the excerpts.** G/tool_registry.rb 60–66 and 186–191 first bounds the handler payload. G/turn_evidence.rb attaches candidates and G/evidence_payload_budget.rb 17–48 applies the second bound to the enriched payload. A multi-variant overflow may shed variant claims or reject. G/tool_projection.rb strips internal metadata and raw stock on catalogue paths. G/orchestrator.rb uses observed records when a result lacks them, and trace sources only when the sources key is absent. An explicit empty list stays empty.

A/agent_runtime.rb 43–47 rechecks answers with evidence. PreviewTurnJob 46–55 selects the completion path and A/preview_turns.rb 68–77 uses COMPLETE_AND_COMMIT for memory. TestChatController 8–20 and 73–101 routes GET and completed create replay through presentation and rechecks answers with evidence, invalidating only a matching memory commit. Clarifications and missing-fact replies still need explicit freshness tests. The original suite exercises stale presentation, preserved newer memory, RLS, fencing and budget controls. This run does not prove multi-worker recovery or independent acceptance.

**Owner trace.** SetupController 31–72 requires both catalogue and active knowledge at completion. CatalogueCsv 153–166 slices the template before typing values. CatalogueFields 4–18 separately allowlists public attributes and variant options. knowledge_gaps_schema_v1.rb 5–18 restricts the database topic list to four. Supplying the missing field directly still loses it at projection, so retrieval alone cannot repair the owner path. The actual quote calculator succeeds once pack count is supplied, isolating arithmetic from pack interpretation.

## Repeat safely

Use the isolated local setup from [Stage B](2.7-stage-b-implementation.md#repeat-the-development-checks), PostgreSQL 16 and Redis 7.4 with no outbound network, no provider credentials, fresh test data and photos off. Mount these harnesses read-only. Use no independent fixtures. Run from PlugentBrain.

```sh
export RAILS_ENV=test POSTGRES_DATABASE=plugent_test PLUGENT_DISPOSABLE_STACK=1 PLUGENT_PHOTO_MATCHING_DISABLED=true
export H=../plan/phase-2-improvements/harnesses
bundle exec ruby "$H/option_b_scorecard_test.rb"
bundle exec ruby "$H/dev_50_suite.rb"
bundle exec rubocop -c .rubocop.yml "$H"/option_b*.rb
```

The schema snapshots are copies of the archived JSON at lines 246–282 and the B21 full schema. The protected variant derives from the latter. Scripts deliberately live outside the two-worker harness whose global seed requires a different diagnostic database. Existing fixtures, journeys and checks remain unchanged. No application path loads the comparison. Replace characterization expectations when their assigned fixes land and preserve the original result in the external receipt.
