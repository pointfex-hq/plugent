# Gemini free-tier quota check

Orion confirmed this project uses Google AI Studio Free. Google's public documentation directs project owners to the AI Studio limits screen for the model's active requests per minute, tokens per minute and requests per day. The project's exact RPM/RPD are unverified because the API key does not provide console access. [Google rate limits](https://aistudio.google.com/docs/rate-limits) · [Model limits screen](https://aistudio.google.com/rate-limit)

The serial repeat used six synthetic calls at least 21 seconds apart, no retries, and the same five-second deadline. It completed four calls, returned zero HTTP 429s, and timed out twice. Completed p50/p95 were 1.430/3.615 seconds; all-attempt p50/p95 were 1.450/5.001 seconds. The pause was a conservative test setting, not a verified project quota. The small sample cannot establish production throughput. [Request results](../P2-03_THROTTLED_LATENCY.jsonl)

Orion also supplied an optional Groq key in the private local environment. This benchmark used Gemini only. Test Chat runs from verified templates without either provider.

## Run 2 verification · December 9, 2026

The private console could not be inspected. Active RPM, TPM, RPD and billing status remain independently unverified. Orion reported Free. The adapter lists `gemini-3.1-flash-lite` as its priced model. The private env had a Gemini key and no `PLUGENT_GEMINI_MODEL` setting. The isolated walkthrough had no provider credentials. No new benchmark ran. The existing rows show four HTTP 200s and two deadline errors. This sample cannot establish sustained throughput. [Google limits](https://aistudio.google.com/docs/rate-limits) · [Adapter](../../PlugentBrain/app/services/plugent/assistant/gemini.rb) · [Timing rows](../P2-03_THROTTLED_LATENCY.jsonl)

There were zero literal matches for either currently configured credential in 9,183 tracked files, 10,881 Git objects from reachable history and reflogs, or 112 pertinent local artifacts and available demo Rails and Sidekiq logs. The reserved holdout was skipped. This scan covers the current configured values and checked locations. The earlier key exposed in chat needs revocation and private replacement if Orion has not already done so. Rotation is unverified. [Run 2 evidence](P2_RUN2_VERIFICATION.md)
