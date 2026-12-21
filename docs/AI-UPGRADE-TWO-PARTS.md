# Plugent AI upgrade in two parts

**Current foundation companion (proposed, revision 2):** [S01–S06 specifications](specs/assistant/README.md) and [shared contracts and gates](specs/assistant/CONTRACTS_AND_GATES.md) fill durable-channel, retrieval/cache and operations details. They reuse B21 wire contracts and preserve B09/B19 runtime safeguards. Their case tables are not executed acceptance evidence. Use the [planning audit](specs/assistant/PLANNING_AUDIT.md) to trace design corrections.

A proposed showcase schedule for the [full B01–B39 plan](true-agentic-upgrade-plan-by-orion.md). Keep the existing B01–B09 work and offline Test Chat as the baseline. This schedule changes priorities for a private demo. The original release and paid-test requirements still apply.

## Part 1 · Show one convincing sale in Owner Test Chat

1. **Prepare one shop.** Publish three fictional products, a few real combinations of size and color, a delivery fee and a return policy. Keep a second shop with the same SKU to test isolation. Use the existing Owner screens.
2. **Build one complete conversation.** Let the model interpret English, Bangla and Banglish, ask one useful clarification, remember the selected option and handle a correction. Use code to verify the product, availability, policy conditions and exact total against published facts. Start with the protected reply approach for this demo. Keep the final model choice open.
3. **Prove it offline.** Ask for two black XL shirts, change the size, then ask for delivery to Sylhet. With a matching option at 950 BDT and a confirmed fee of 120 BDT, the total must be 2,020 BDT. Ask about an unknown arrival date. Expect an honest uncertainty or handoff. Edit and publish a price, then repeat. Reject wrong items, stale facts, private data and cross-shop leakage. Only accepted turns update memory.
4. **Live AI test 1 · Private showcase.** After the required checks and separate written authorization, run the fictional buyer journey through the real model in Owner Test Chat. Try three unscripted variations across the languages. Record answers, sources, latency and cost. Pass only if the model handles corrections and missing facts safely and all commercial facts are correct. Keep customer messaging off.

Use selected work from B10–B15, B16–B26 and B27–B29. Retain access checks, spend limits, timeouts, stale-answer protection and a stop control from day one. If an earlier paid pilot is not approved, demonstrate offline and leave this test pending.

## Part 2 · Make it reliable across different shops

1. **Broaden the conversations.** Add unfamiliar attributes and units, complex variants, multi-item carts, overlapping policies, longer memory, interruptions, handoff and Owner correction workflows. Cover service and knowledge-only shops.
2. **Finish reliability and operations.** Complete the remaining B10–B29 work. Exercise duplicate requests, outages, provider changes, spending limits, restore and rollback. Finish Admin reporting and interface polish. Freeze and verify the candidate under B30–B32.
3. **Live AI test 2 · Full evaluation.** Under the B33–B39 process, compare model-written and protected replies on identical fictional conversations. Record correctness, usefulness, speed and spend. Obtain the Owner choice, run independent language and load checks, and document recovery and outstanding risks before release approval.

Both live tests require their own approved scope, provider, model, rates, call and spending caps. The proposed route is Torve AI laguna-xs-2-1 through the existing server-side adapter. No live test or release is authorized by this report.
