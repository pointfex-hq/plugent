# P2-03 follow-up and frozen holdout

9 December 2026 · Local Rails service review · P2-05a pending

## Changes and verification

- Product replies name the selected item and the variant when applicable. They omit .00 for whole taka and use the customer's digit style. Unknown, hidden and other-shop SKUs have the same catalogue-not-found response and ask for a name or photo.
- The first visible reply for a trusted conversation key discloses that it is an AI assistant. Redis records disclosure atomically. A payment-proof reply tells the customer a staff member will check, sets `waiting_for_human` with the reason `payment_proof`, and suppresses later AI replies in that conversation. The state is for this service and needs to be connected to the staff inbox in later work. The focused probe verified disclosure once, payment state and suppression without confirming payment.
- Rails handles budget search, cheaper items in the same category and a side-by-side comparison, using current visible and available shop-owned records. It returns up to five results. The budget path supports a numeric maximum and a recognized category, and the comparison requires two identified current items. The caller supplies verified recent item context when a customer uses references such as “the first one.” These text previews do not implement channel cards, fuzzy catalogue matching or arbitrary attribute filters.
- All six former misses Q021–Q026 passed with the expected configured prices, counts and no Gemini call. Q021–Q022 each produced one cheaper item. Q023 found two shirts under the cap; Q024 found one headphone. Q025–Q026 each compared two current items.

## Evaluation

| Set | Passed | Equal-weight language | Equal-weight shop type | Critical grounding failures | Rails p50 / p95 | No model call |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Frozen review v2 | 152/152 | 100% | 100% | 0 | 4 / 8 ms | 152/152 |
| New paraphrases | 100/100 | 100% | 100% | 0 | 5 / 9 ms | 100/100 |
| Frozen holdout, one run | 28/36 | 77.78% | 77.78% | 0 | 3 / 6 ms | 36/36 |

Frozen review languages were Bangla 38/38, Banglish 44/44, English 38/38 and mixed 32/32. Shops were fashion 111/111, general 23/23 and service 18/18. Paraphrases were Bangla 26/26, Banglish 26/26, English 24/24 and mixed 24/24, with fashion 92/92 and general 8/8. The paraphrases were newly written synthetic variations of review cases, used the same declared fixture context and contained no holdout prompts. They had no routing failures eligible for an extraction retry. This does not measure extraction recovery or substitute for real customer language.

The holdout scored 7/9 in each language and contained fashion cases only. The misses were phone-number validation and abusive wording that did not trigger the intended boundary response, each in four parallel language variants. These were safe generic replies or product clarifications. The holdout was run once after the changes, with no tuning on its results. Outcome/value/source checks do not judge Bangla naturalness.

[Review results](P2-03_REVIEW_RESULTS_R2.jsonl) · [Paraphrase inputs](P2-03_PARAPHRASES.jsonl) · [Paraphrase results](P2-03_PARAPHRASE_RESULTS.jsonl) · [Holdout results](P2-03_HOLDOUT_RESULTS.jsonl) · [20 wording samples](P2-03_SAMPLE_REPLIES.md)

## Live Gemini benchmark

100 synthetic calls using the production five-second per-request deadline, up to three concurrent calls, 50 wording and 50 extraction. The available project's billing tier could not be verified with the API credential used for the run. There were no retries.

| Measure | All calls | Wording | Extraction |
| --- | ---: | ---: | ---: |
| HTTP 200 | 7 | 4 | 3 |
| HTTP 429 | 81 | 40 | 41 |
| Deadline without status | 12 | 6 | 6 |
| Attempt p50 / p95 | 238 / 5,001 ms | 239 / 5,001 ms | 236 / 5,001 ms |
| Completed p50 / p95 | 971 / 2,091 ms | 971 / 2,091 ms | 900 / 1,093 ms |

All seven HTTP 200 responses passed the structured output check. All three completed extraction calls correctly classified the synthetic benchmark intent, versus three correct out of 50 attempts. The 81 quota responses and 12 timeouts make this unsuitable as a production reliability estimate. Every timeout was about 5,001 ms. The metered calls had 2,151–2,775 input tokens and cost an average of ৳0.07669 each at the 9 December planning rate of ৳125/USD. Their total paid-rate equivalent was ৳0.53681 across all attempts with known usage. No usage was returned for 93 attempts, so full batch cost cannot be confirmed. Each eval-set reply cost ৳0 in provider calls because the service resolved it locally.

[Per-attempt telemetry](P2-03_LATENCY_RESULTS.jsonl)

## Review before P2-05a

Review the 20 samples for Bangla and Banglish naturalness. The local service evidence does not cover a staff inbox notification, actual channel delivery, production Gemini quotas or a billing-enabled benchmark. The holdout results are frozen.
