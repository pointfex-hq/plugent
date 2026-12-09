# Gemini free-tier quota check

Orion confirmed this project uses Google AI Studio Free. Google's public documentation directs project owners to the AI Studio limits screen for the model's active requests per minute, tokens per minute and requests per day. The project's exact RPM/RPD are unverified because the API key does not provide console access. [Google rate limits](https://aistudio.google.com/docs/rate-limits) · [Model limits screen](https://aistudio.google.com/rate-limit)

The serial repeat used six synthetic calls at least 21 seconds apart, no retries, and the same five-second deadline. It completed four calls, returned zero HTTP 429s, and timed out twice. Completed p50/p95 were 1.430/3.615 seconds; all-attempt p50/p95 were 1.450/5.001 seconds. The pause was a conservative test setting, not a verified project quota. The small sample cannot establish production throughput. [Request results](../P2-03_THROTTLED_LATENCY.jsonl)

Orion also supplied an optional Groq key in the private local environment. This benchmark used Gemini only. Test Chat runs from verified templates without either provider.
