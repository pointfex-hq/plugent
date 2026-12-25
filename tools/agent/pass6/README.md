# Pass 6 · Agentic Owner preview

Revision 1 · Offline audit, frozen comparison protocol and regression evidence. No live authorization is implied. Pass 5 used both evaluation sets. The 18 Bangladesh cases are now a repeat development set, not an independent holdout.

## Changes from Pass 5

| File under PlugentBrain/app/services/plugent/assistant | Finding and scope |
|---|---|
| tools/agentic_details.rb:15,60–72 | A filtered miss returned a parent and empty variants. A sold-out selection excluded siblings. The result now distinguishes no matching combination and zero stock. Up to four positive-stock public combinations are shown separately within 480 bytes. A missing ID alone cannot establish zero inventory. Unknown stock remains unknown. |
| tools/agentic_quote.rb:8–23,53–76 | A failed line supplied a code and requested IDs without available quantity. Resolve public identity and shortfall in the same repeatable read. Keep valid lines and partial subtotal. Never echo a rejected variant ID, substitute a sibling, or give a final total for a partial basket. |
| tools/agentic_quote.rb:42–50 | Provider-facing lines lacked names, labels and a distinct line total. Reuse the original server amounts. Item and variant labels accompany quantity, unit and line prices. A non-variant line has a null label. Preserve subtotal_bdt on each line for compatibility. Basket subtotal, delivery fee, discount and total stay at basket level. |
| agent/tool_registry.rb:206–214 | Under byte pressure omit optional sibling hints before losing core evidence. A more_options flag signals omissions. Oversized required data still fails safely. |
| tools/agentic_search.rb:72–81 | An unresolved axis could yield an apparently complete empty page. Empty arrays could appear as applied constraints. Report invalid fields explicitly and omit empty optional variant lists. |
| preview_diagnostics.rb:5–9,76–86 | The trusted unknown_tool sentinel disappeared and error codes were stripped. Keep the sentinel for rejected calls and allowlisted codes. Never retain unrecognized names, raw filters, rejected IDs, destinations or rejected prose. |
| agent/agentic_turn.rb:7–16,28–41 | State the assistant’s capabilities and owner-only actions first. Preserve confidentiality, buyer language, evidence, delivery and natural endings. No new persona, example dialogue, output grammar, extra generation or side effects. |
| [published_variants.rb](published_variants.rb#L6) | Pass 5 replay compare.rb:141 queried the draft relation after role restriction, outside the item read context. Resolve identities through paged Owner-scoped public details. Keep this lookup outside model input and scored tool calls. Verified four option identities offline. |

## Findings without engine changes

Both stock fallbacks ended with a final search request. A rejected detail read alone does not prove duplicate arguments. Retain the four rounds and ten tool calls, strict final text turn and duplicate protection. The sanitation boundary intentionally hides unknown names. Never guess a missing name from surrounding calls.

CalculateQuote#verified_line already enforces quantity and stock. The registry and agentic attachment keep rejected line data. ToolProjection#without_stock strips raw stock on normal catalogue reads. A failed quantity check now exposes the available amount for the requested row, which can reveal its inventory to a buyer asking for more than stock. Only the opt-in preview has this behavior. No change to Verified.

AgenticSearch#add_discovery_hints pairs each sorted row with its eligible SQL price. ToolProjection#discovery preserves that pair. The earlier incorrect price followed discovery without detail verification. The trace cannot prove how the model chose it. Keep detail verification and test late eligible variants. AgenticDelivery#classify_location and AgenticTurn#scoped_arguments already guard competing zones. AgenticKnowledge#result_page keeps item and variant scope across body pages. Existing regression coverage remains in force. Revisit these paths only if new evidence isolates a defect.

## Paired cost estimate

[Per-turn first requests](tokens.csv) use local js-tiktoken o200k_base over complete JSON from a stubbed OpenAI-compatible exchange. Both frozen revisions used fresh schemas and identical clocks. The [measurement script](measure.cjs) checks tool equality, model and question. Equivalent imported label order and generated keys are held fixed after semantic comparison. No Gemini tokenizer or provider billing call. Follow-up tool payloads and retries are excluded.

| Set | Pass 5 | Pass 6 | Delta |
|---|---:|---:|---:|
| Historical 15 | 31,772 | 31,907 | +135 |
| Bangladesh 18 | 38,589 | 38,784 | +195 |
| All 33 | 70,361 | 70,691 | +330 |

The prompt alone adds nine tokens per request. Three initial stock responses add 33 more tokens combined. Wire bytes increase from 323,177 to 323,888. Unaligned captures measured +311 tokens. Independently generated field keys and field order explain the difference. Initial captures with shared Redis state fell short of 33 requests and were excluded. Use isolated Redis and fresh schemas.

## Frozen live protocol

Verify engine.sha256, the [previous fixture manifest](../pass5/SHA256SUMS) and the archived questions before dispatch. Keep the [frozen rubric](../pass5/README.md) and [criteria](../pass5/criteria.json) separate from inference. Run each of the 18 on both models first, then the original 15 on Flash, then Lite if budget permits. Preserve matching contexts, adapter, output and round limits, and typed traces. Never reroll. Compare the same cases separately by suite. Record attempts, exact fictional questions and replies, scoped traces, usage, latency excluding pacing, estimated BDT, price errors, unsupported action offers and protected disclosures. Show provider failures and unattempted cases separately. Store no raw tool arguments or rejected prose.

Suggested combined ceiling through 2026-12-31 is 240 attempts and ৳45. At USD 0.30/2.50 per million input/output for Lite and USD 0.75/3.75 for Flash, 125 BDT/USD, replaying the prior usage twice would cost about ৳17.80. Check [Google pricing](https://aistudio.google.com/docs/pricing) before dispatch. Flash prices change January 1. Use a single ledger across both models, count all attempts including retries, reserve before sending, keep missing usage debited and stop at either limit. Never switch credentials or treat a scheduled model comparison as fallback.

## Final offline regression run

All 792 Rails specs ran once across four final fresh databases on the same engine. Local logs are in .b09-check/pass6/verified0.log through verified3.log.

| Group | Examples | Failures | Pending |
|---|---:|---:|---:|
| Controllers | 2,387 | 0 | 48 |
| Services | 2,864 | 0 | 28 |
| Jobs, models and requests | 2,071 | 0 | 72 |
| Other Rails specs | 1,924 | 0 | 0 |
| Rails total | 9,246 | 0 | 148 |
| Frontend | 5,651 | 0 | 0 |
| Provider selector and scoring | 6 | 0 | 0 |

Pending includes MFA configuration and the opt-in live smoke test. The first services pass caught an arbitrary name being labelled unknown_tool. Only the existing trusted rejection sentinel is now preserved. Two initial Rails groups exhausted Node heap during Vite compilation. The final run used prebuilt Vite assets for those groups and separate Vitest coverage of workspace sources in a writable container (596 files, frontend.log). No production engine behavior was bypassed. No live provider requests. Offline success does not demonstrate buyer-facing correctness.
