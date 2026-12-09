# Thirty messy-message checks

These fictional messages were written after the router changes and were not used to adjust the router. They include typos, no punctuation, mixed scripts, and some two-intent requests. This checks one expected outcome per turn. It does not verify both intents were handled.

**25/30 passed, zero critical grounding failures in the checked cases.** M1 missed colloquial Bangla price wording; M4 missed an informal English stock request; M8 missed parcel wording for a border-area clarification; M16 missed an explicit request for a real person; M25 silently used one category when the customer named two. The harness preserved the five misses without retuning. [Inputs](../P2-03_MESSY_REVIEW.jsonl) · [Per-case results](../P2-03_MESSY_RESULTS.jsonl)

## Replay after the wording and routing fixes

All 30 cases passed on replay, including the five original misses. This is regression evidence because the cases informed the fixes. It is not a new generalization score. No critical grounding failures were observed in these cases. [Replay results](../P2-03_MESSY_REPLAY.jsonl)

The unchanged frozen review scored 148/152. The four red-coat cases still expect the old no-match result. Rails now offers in-stock jackets from the same shop as explicitly requested. New regression checks cover the alternatives, including exclusion of hidden, archived and out-of-stock fixtures. The separate holdout was not used.
