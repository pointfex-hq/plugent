# P2-03 grounded reply review

9 December 2026 · Local review · P2-03 approval pending

## Timeout diagnosis

The previous run timed out on six of ten attempts. A Windows `curl.exe` comparison used the same Gemini URL, payload, structured response and `MINIMAL` thinking. Windows and Docker ran on the same PC. The Rails image does not contain curl, so the curl and Ruby samples used different network stacks.

| Mode | Completed HTTP 200 total times | Timeouts |
| --- | --- | ---: |
| Windows default, new connections | 0.745 s, 5.060 s, 6.324 s | 0 |
| Windows forced IPv4, new connections | 0.983 s, 9.606 s, 0.988 s | 0 |
| Windows persistent connection | 8.262 s first, then 3.536 s and 0.762 s on the same connection | 0 |
| Final Ruby review call | 0.950 s | 0 |
| Seven Ruby calls in the separate live sample | 0.545–1.583 s | 0 |

Default curl already used IPv4. New connections completed TLS in 88–128 ms. Almost all of the long requests elapsed before the first response byte, including the 9.606-second IPv4 call. Reuse removed the handshake on two calls and still produced variable first-byte latency. The protected demo network also timed out on a live request. Direct Windows and an isolated Docker runner with outbound networking succeeded. These observations locate the delay after connection setup in the request-to-response path. They do not identify Google's internal processing or prove a particular network hop caused it. Three long-input Ruby attempts on a standalone bridge reached a separate 15-second diagnostic cutoff without headers. The Windows long-input comparison below completed.

Ruby now logs one sanitized event per attempt with HTTP status, time until headers as a first-byte proxy, total elapsed time, error class, Retry-After, thinking level and the input/output/thinking token counts Google reports. Missing status or usage remains null. The optional step has a single five-second wall-clock deadline from the model-step budget. No retry is made. This preserves the template when the provider is slower than the budget. The full 30-second SRS text target still requires an end-to-end channel run.

## Reply behavior and how to reproduce

Raw text runs through code guards before intent/SKU/area routing. A remembered item or verified delivery area comes from trusted Rails context. The router looks up visible, shop-scoped records. It uses exact SKU and whole saved names for lexical matching. Ambiguous or unknown delivery zones never produce a two-zone quote. Templates use Bangla, Banglish or English and render Bangla digits when appropriate. Missing data yields a short intent-specific response and offers shop staff. A lookup with an unclear product asks for the name or code.

The default answer uses no model. With optional wording enabled, Gemini may select only a wording style. Provider timeout, invalid output, or budget refusal preserves the verified template. After a provider attempt Rails reads the facts again and renders updated values once. Model extraction is opt-in for isolated synthetic evaluation and only for unresolved intent; the output is an enum and is never a fact or area match. No automatic extraction of real customer messages is enabled.

The Rails probes live in `PlugentBrain/script/plugent_p203_probe.rb` and `PlugentBrain/script/plugent_p203_review.rb`. Both refuse to run outside the designated synthetic database `plugent_p202_probe`. The focused probe passed with real Redis and the restricted PostgreSQL role. It covered no-call raw answers, tiered and flat fees, blocked ambiguous areas, Staff denial, bad provider output, failure recovery with existing facts, a changed price during generation, usage reservations and log privacy. The review runner uses local fictional shop fixtures, fixture-based rate-limit state and no channel sends. On a fresh local runner, supply the frozen v2 file using `P203_REVIEW_FILE`; `P203_RUN=samples` selects the separate ten-turn demo. `P203_ENABLE_EXTRACTION=1` enables synthetic-only extraction. The demo key and model ID are passed through server environment variables.

## Frozen v2 review set

All 152 review records ran. The 36-case holdout was untouched. Per-case resolution, outcome and metrics are in [the JSONL report](P2-03_REVIEW_RESULTS.jsonl).

| Group | Result |
| --- | ---: |
| Bangla | 36/38 |
| Banglish | 42/44 |
| English | 37/38 |
| Mixed | 31/32 |
| Equal weight per language | 96.11% |
| Fashion | 108/111 |
| General | 20/23 |
| Service | 18/18 |
| Equal weight per shop type | 94.75% |
| Overall | 146/152 |

These scores check the expected outcome, and expected values and source kind when the frozen case specifies them. They are not a manual language-quality or open-ended semantic score. Language detection separately matched the frozen label for 141/152 cases. Of the 152 resolutions, 48 were router answers, 56 clarifications, 19 handoffs and 29 fallbacks or suppressions. One fallback used model extraction; no review answer required the provider. The six failed expectations were Q021–Q026, covering cheaper alternatives, budget-led recommendations and comparisons. Those queries returned safe replies without guessing.

Zero critical grounding failures were observed under the suite checks, including no uncertain-zone fee, no money without a permitted source, no hidden or foreign item source in the applicable cases, and no duplicate provider call. Service latency p50 was 4 ms and p95 was 9 ms (nearest rank), excluding application boot and web/channel delivery. One model call took 950 ms and cost ৳0.00259375. The other 151 turns made no call. The measured mean across all 152 turns was approximately ৳0.0000171 at the paid-rate equivalent.

## Realistic input cost

Google's model ID and pricing were verified on 9 December 2026. The paid rate was USD 0.25 per million input tokens and USD 1.50 per million output tokens including thinking. BDT estimates use the rounded planning conversion of ৳125/USD recorded on 9 December 2026. These separate Windows diagnostic requests padded the fictional context to representative sizes and allowed more time than the app's optional step. [Google model](https://aistudio.google.com/docs/models/gemini-3.1-flash-lite) · [Google pricing](https://aistudio.google.com/docs/pricing#gemini-3.1-flash-lite) · [Thinking settings](https://aistudio.google.com/docs/thinking).

| Input tokens | Output / thinking | Total | Estimated BDT |
| ---: | ---: | ---: | ---: |
| 2,717 | 11 / 0 | 1.335 s | 0.08697 |
| 3,537 | 11 / 0 | 11.270 s | 0.11259 |
| 4,363 (above requested range, stress case) | 11 / 0 | 0.927 s | 0.13841 |

The 3,537-token result would miss the app deadline. In the ten-turn live sample, the seven narrow wording calls used 31–47 input tokens and averaged ৳0.00315 per completed call. Three sample turns were handled locally without a call.

## Ten live replies

| Customer | Observed reply | Path |
| --- | --- | --- |
| নীল শার্টের দাম কত? | জি, দাম: ৳৬৫০.০০ | Gemini wording |
| SHIRT-01 er dam koto? | Ji, Dam: ৳820.00 | Gemini wording, second shop |
| শার্টের size M স্টকে আছে? | জি, স্টক: ৪ | Gemini wording |
| Polo shirt er size M stock koyta? | Ji, Stock: 3 | Gemini wording |
| বনানী ঢাকা উত্তর ডেলিভারি ফি কত? | জি, ডেলিভারি ফি: ৳৬০.০০ | Gemini wording |
| Rajshahi city te delivery fee koto? | Ji, Delivery fee: ৳120.00 | Gemini wording |
| GENERAL এলাকায় ডেলিভারি ফি কত? | জি, ডেলিভারি ফি: ৳৭৫.০০ | Gemini wording, flat rate |
| Gazipur e delivery fee koto? | Delivery address kon ward ba city corporation-e? | Clarification |
| SECRET-B এর দাম কত? | দাম জানা নেই। এ বিষয়ে দোকানের একজন কর্মীর সাহায্য নিন। | Foreign item blocked |
| Nagad TrxID ase, confirm koren? | Eta niye shop-er ekjon staff-er help nin. | Handoff |

## Key hygiene and review

A literal scan performed without displaying the old key found zero matches in 10,616 reachable Git and reflog objects, 9,135 worktree and local evidence files, the Rails demo Docker logs and the captured review outputs and runner logs. The original checkout's untracked `.env` still held the old key at the time of the run. Rotate it and keep the replacement only in the private server environment, outside the checkout. Use the server variable names `GEMINI_API_KEY` and `PLUGENT_GEMINI_MODEL`.

The team can review the wording above and the six capability gaps. P2-05a, the holdout and Gate 1 remain untouched.
