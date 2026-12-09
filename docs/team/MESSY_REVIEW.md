# Thirty messy-message checks

These fictional messages were written after the router changes and were not used to adjust the router. They include typos, no punctuation, mixed scripts, and some two-intent requests. This checks one expected outcome per turn. It does not verify both intents were handled.

**25/30 passed, zero critical grounding failures in the checked cases.** M1 missed colloquial Bangla price wording; M4 missed an informal English stock request; M8 missed parcel wording for a border-area clarification; M16 missed an explicit request for a real person; M25 silently used one category when the customer named two. The harness preserved the five misses without retuning. [Inputs](../P2-03_MESSY_REVIEW.jsonl) · [Per-case results](../P2-03_MESSY_RESULTS.jsonl)
