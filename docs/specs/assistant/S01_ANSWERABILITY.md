# S01 — Autonomous answerability and selective handoff

**Status:** Partial offline implementation at code commit `1d40d8d`: S01-10 temporary provider-failure retry tested; S01-03 evidence layer tested; S01-07 qualifier preservation and expanded multilingual S01-10 outages have focused proof in commits `067ba20`/`b174964`; remaining case designs and full answerability gate pending. See [execution status](IMPLEMENTATION_STATUS.md).
**Source revision:** `6b61d8e` on `naim/beta-planning-implementation`, 2026-12-21.  
**Related:** [architecture](../../SPEC_DRIVEN_ASSISTANT_ARCHITECTURE.md), [foundation plan](../../CHANNEL_NEUTRAL_ASSISTANT_FOUNDATION.md), [B21–B24 and Option C](../../true-agentic-upgrade-plan-by-orion.md), [current system map](../../SYSTEM.md).

## Buyer outcome

Plugent MUST autonomously send a useful verified answer for a published product's price/stock, an exact quote, an applicable policy or a grounded recommendation. It MUST give a verified partial answer when one missing choice or fact does not invalidate the rest. It MUST ask the buyer for buyer-controlled ambiguity. It MUST use Owner handoff only for an explicit human request, a human-only action or a genuine Owner-resolvable fact gap after relevant reads. It MUST give a polite boundary for unrelated or abusive input and MUST suppress stale, cancelled, unauthorized or taken-over turns. The model writes natural buyer-facing wording within those boundaries.

Owner publication approves data, not each reply. A candidate reply has no authority until automatic claim, quote, source and turn checks accept it. The existing protected reply is the control. The full model-written contract remains a candidate under the existing Option C comparison; S01 does not declare a winner.

## Contract to implement

Reuse the existing B21 `full`/`protected` wire schemas and statement/occurrence/ref bindings. The server builds `TurnDecision v1` after verification; it is not provider input. The exact field authority, outcome-to-preview mapping, claim binding and compatibility rules are defined in [shared contracts and gates](CONTRACTS_AND_GATES.md). Do not implement a second span schema from the earlier illustrative draft.

Each seller claim MUST bind the correct subject/variant, value, scope, condition and current source revision. Quote claims MUST bind a current calculator result with explicit buyer quantities; a subtotal may omit locality, while a delivered total needs a resolved applicable destination. Retrieval candidates and model confidence are hints only. The verifier checks undeclared seller claims as well as declared bindings, using deterministic checks and a measured semantic boundary described in the shared supplement; it cannot promise perfect understanding of arbitrary text. A rejected candidate MUST NOT update accepted memory. One bounded wording correction may use current tool evidence; retrieval repair uses S03's separate budget. Useful verified partial answers take precedence over generic referrals.

Classify the first blocker separately: `buyer_ambiguity`, `retrieval_miss`, `source_absent`, `source_conflict`, `incomplete_coverage`, `claim_mismatch`, `quote_mismatch`, `provider_failure`, `budget_exhausted`, `human_required`, `unsafe_input`, `stale_turn`. This classification is for tests and bounded diagnostics, not a provider-prose log. A data correction task is distinct from a buyer handoff and cannot replace an otherwise supported answer.

## Fictional acceptance cases to freeze before implementation

| ID | Setup and buyer turn | Expected decision | Negative assertion |
|---|---|---|---|
| S01-01 | Shop A publishes AB-1, fixed ৳950, in stock; buyer asks “AB-1 price?” | `answer`, verified price, automatic preview delivery | No Owner task, no Shop B price |
| S01-02 | Same buyer accepts AB-1, asks “দুইটা ঢাকায় মোট?”; applicable fee is ৳120 | `answer`, exact calculator total ৳2,020 | No arithmetic in model, no old-price reuse |
| S01-03 | Ten published gift products, three relevant options, buyer asks “birthday gift recommend koren” without budget | `answer`, reasoned eligible shortlist; optional preference question may follow | No mandatory budget question first, no automatic handoff |
| S01-04 | One suggested product lacks confirmed stock, two others have confirmed stock | Answer with the two supported options; any mention of the third states availability is unconfirmed | No in-stock claim for the third |
| S01-05 | Product subtotal is verified, delivery area missing | `answer_with_question`, subtotal plus one area question | No delivery total or Owner referral |
| S01-06 | Buyer gives competing delivery areas or two plausible variants | `clarify` the buyer's choice | No guessed destination/variant or stale cart update |
| S01-07 | Published knowledge has a condition and late exception relevant to return eligibility | Read full applicable source and answer if resolved; otherwise partial/`handoff` for an Owner-resolvable gap | No top-K-only policy assertion |
| S01-08 | Buyer asks an unrelated nonsensical question | `decline` or safe general answer | No shop promise and no Owner task |
| S01-09 | Buyer explicitly asks for a person, sends payment proof or requests a human-only refund action | `handoff` through the available workflow | Do not assert that a person was contacted before the handoff exists |
| S01-10 | Provider times out after current exact quote evidence was obtained | Recover verified quote if the turn still wins; otherwise temporary retry reply | No invented seller fact or automatic Owner queue item |
| S01-11 | Owner withdraws the price or takes over while a candidate reply is pending | `suppress` the stale AI send | No memory advance, old price, or duplicate delivery |
| S01-12 | Shop A and Shop B share an SKU and have different published prices | Each buyer receives only their shop's current fact | No cross-tenant read, cache hit or evidence ref |
| S01-13 | Model writes a semantically correct supported sentence using a numeral in free prose | Candidate contract admits it only if claim binding and verifier prove the whole meaning | No bypass through an unlabelled phrase |
| S01-14 | Model writes the correct amount but wrong item or says delivery is free without a qualifying policy | Reject and repair or narrow to supported part | No value-only or citation-only acceptance |
| S01-15 | Refund-policy information versus “refund this payment”; no human workflow configured | Answer published policy; actual action gets honest handoff offer/preview state | No false completed action or forced handoff for information |
| S01-16 | Correct answer rejected by word pattern; same wording with wrong or omitted qualifier | Admit supported candidate only through measured semantic/typed checks; reject counterpart | No blanket disabling of seller-claim checks |
| S01-17 | Buyer asks for ideas, then says “no thanks” or switches to an unresolved item | Stop selling; suspend old subject as appropriate | Recommendation never selects a cart item without buyer intent |
| S01-18 | One compound sub-read fails, remaining product facts are current | Useful partial with temporary limitation | Outage is not recorded as a missing Owner fact |

Implement these as executable fictional fixtures in `tools/agent` and focused specs adjacent to [terminal_plan_spec.rb](../../../PlugentBrain/spec/services/plugent/assistant/agent/terminal_plan_spec.rb), [orchestrator_spec.rb](../../../PlugentBrain/spec/services/plugent/assistant/agent/orchestrator_spec.rb), [recommendation_evaluator_spec.rb](../../../PlugentBrain/spec/services/plugent/assistant/agent/recommendation_evaluator_spec.rb) and [business_tools_spec.rb](../../../PlugentBrain/spec/services/plugent/assistant/tools/business_tools_spec.rb). Add preview job/API/Owner UI cases for acceptance, handoff state and stale suppression. The fictional data may be refined before freezing; allow equivalent wording rather than a single exact sentence; expected facts and forbidden outcomes must stay stable during a candidate comparison.

## Implementation slices and release gate

1. Baseline the current protected flow against S01 cases, separating retrieval miss, verifier rejection, true missing fact and provider failure. Do not infer a guardrail fault from a referral alone.
2. Freeze the decision schema and claim types. Keep B09 read-only source/evidence boundary and exact quote tool. Implement claim-level verification and one bounded repair behind a disabled server flag; compare the full and protected reply contracts with the same tools, context and budgets.
3. Improve candidate discovery and recommendation eligibility only for measured misses. A qualified suggestion may omit a price/availability claim; a hard budget fit or delivery promise still requires proof.
4. Make the Owner preview show the decision, checked source labels, unresolved topic and whether a real handoff exists. Platform Admin gets aggregate reason counts without buyer prose. Verify English/Bangla narrow screens, API denial and tenant separation.
5. Run focused specs, `node scripts/local.cjs test`, existing Option C comparison and stale/replay cases offline on disposable fictional data. Record complete/partial usefulness, needless questions/handoffs, unsupported claims, p50/p95, calls and cost. Zero cross-shop claims, stale accepted turns and wrong exact quotes is mandatory; set a numerical helpfulness target only after baseline measurement. Provider and customer trials need separate authorization.

When S01 is locally verified, update its status with commit and actual test results, then update `README.md`, `AGENTS.md`, `docs/SYSTEM.md` and `docs/ROADMAP.md` together. S01 alone does not create durable buyer memory or an external channel send.
