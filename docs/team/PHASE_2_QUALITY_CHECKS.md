# Phase 2 engineering checks · 14 December 2026

> Read the follow-up on 539c252 below for the latest counts in this report. [Current status and evidence](STATUS.md#start-here)

Base 048ec4e. Development evidence only. No customer traffic or independent acceptance scoring.

## Photo development

Two synthetic shops, 12 eligible products, 24 reference images and 44 caption-free queries. CatalogueImageBytes normalized the JPEGs, IndexCataloguePhotoJob indexed the references with center-white-v3, and PhotoMatches ran as a restricted PostgreSQL role with a development quota stub. Both baseline and final runs used real encoder requests. The intermediate palette experiment reused query vectors. The reviewer folder was excluded.

| Development measure | Baseline | Candidate |
| --- | ---: | ---: |
| Expected product in first three | 19/24 | 19/24 |
| Absent product returned a suggestion | 10/10 | 4/10 |
| Wrong-shop query returned an in-shop suggestion | 6/6 | 4/6 |
| Unrelated photo returned a suggestion | 2/4 | 0/4 |

An image can occur among the nearest neighbours for multiple crops. Keep its best distance only. For caption-free shortlists, compare a 48 by 48 foreground colour histogram against the matched reference and up to one other current eligible reference. Require half the colour mass to overlap when measurable. This can remove a suggestion and cannot introduce one. A 0.55 trial lost a positive case. The 0.50 setting retained all prior hits. The set is small and was used for tuning. Lighting and background changes can cause errors. Eight false accepts remain. Keep the photo gate open.

## Local worker benchmark

Run script/plugent_preview_candidate.rb under the disposable settings in PHASE_2_4_EVIDENCE.md. Rails test reloading consumed much of the worker time outside Active Job execution. Disable reloading only during the disposable benchmark. The three runs used five worker threads and five submission threads across 50 synthetic sessions with scripted responses. The baseline overlapped the start of the encoder run, so timings are indicative.

| Run | Mean seconds | p50 | p95 | Within 30s |
| --- | ---: | ---: | ---: | ---: |
| Baseline | 14.41 | 13.70 | 17.75 | 100/100 |
| Fixed application tree | 2.80 | 1.58 | 4.82 | 100/100 |
| Repeat | 2.67 | 1.64 | 4.34 | 100/100 |

Each run also passed timeout, quota and malformed-output probes. Production configuration is unchanged. Target-host HTTP performance with real provider latency is unmeasured.

## Regression suite and languages

Run the Plugent specs under spec/db, spec/jobs, spec/requests and spec/services. The full run reported 269 examples, zero failures, one opt-in live smoke skipped. RuboCop reported zero offenses in nine changed Ruby files.

Run the agent_e2e_spec.rb examples matching "Groq multilingual" to repeat the four scripted HTTP probes. Each traversed Groq serialization, tool lookup, real RLS and grounded rendering of the Black L variant at BDT 1900. English, Bangla, Banglish and mixed inputs passed. This tests adapter integration only. Live model quality, provider comparison and fluent human review remain open.

## Follow-up on 539c252 · 14 December 2026

This update supersedes the development counts above. Independent acceptance is pending.

### Step 3 · Photo matching

A narrow product was excluded from colour sampling when it occupied less than 10% of the reference. Two offset colour grids reduce sensitivity to a channel crossing a bin edge. The first trial found 18/24 positives. Lowering the minimum visible area to 5% restored the lost hit. The final run returned the correct product for 19/24 positives and returned a suggestion for 7/20 negatives. The previous single grid produced 19/24 and 8/20. Both colour changes have focused regression tests. This development set was used for tuning and remains below the required quality level. No reviewer images were scored.

### Step 6 · Exploratory language and recommendation evidence for #18

Ran the Rails agent as a restricted database user with two fictional items, four fresh sessions and Groq openai/gpt-oss-20b. First asked for the price of SYN-101, then its material, then a panjabi within BDT 1500. Across 12 turns in English, Bangla, Banglish and mixed language, three price replies correctly gave BDT 1450, seven turns encountered provider quota, one returned invalid output and one clarified an already explicit Banglish budget.

The parser now recognizes “1500 takar moddhe” and similar spellings. Malformed or conflicting limits still trigger clarification. A paced Banglish repeat returned the correct price and recommendation. The material follow-up failed with an HTTP 400 and a safe fallback. Across both runs there were 23 outbound requests, with a conservative estimated reservation of USD 0.025609. No claim about the invoice or independent language quality. The named fluent review is pending.

| Prompt | Evidence and response |
| --- | --- |
| 1500 takar moddhe ekta panjabi suggest koren | Live retry. One tool, catalogue_item source. Blue Cotton Panjabi at BDT 1450, in stock, Cotton. The BDT 2300 option was excluded. |
| Why is it more expensive? | Scripted comparison with two get_product_details inputs, item IDs 1 and 2 at revision 1. Cotton at BDT 1800 available, Silk at BDT 2900 availability unknown. The price_comparison claim did not invent a reason. |
| Actually the white one in L | Authenticated scripted correction with one get_product_details call, catalogue_item and variant sources. White L at BDT 1800 replaced Black L at BDT 1900. |

Exploratory provider comparison using identical scripted HTTP tool responses for Groq and OpenAI-compatible adapters. Both returned a grounded Cotton recommendation within BDT 2000 using one tool and a catalogue_item source under RLS. Run agent_e2e_spec.rb with the filter “same Banglish”. This compares adapter behaviour only. There was no second live model test.

### Step 8 · Integration and recovery for #49

Local Linux Docker, Rails test with fixed classes, Puma on loopback, Sidekiq concurrency five, PostgreSQL with pgvector and isolated Redis. Used the scripted provider in script/plugent_preview_candidate.rb with PreviewTurnJob routed to Sidekiq and a restricted runtime login. Two fictional shops had the same CHECK-01 SKU at BDT 1347 and BDT 2896. Each had 25 owners. Ran the repository verify-preview.cjs host command against this local stack, separate from the earlier Rails session benchmark.

- All 50 concurrent HTTP conversations completed both turns with the correct scoped price. Zero failures, mean first reply 2005 ms, p50 1851 ms, p95 2725 ms, all 100 within 30 seconds.
- For 100 jobs, queue wait p50/p95 was 528/1088 ms and worker elapsed time was 172/321 ms. The two Redis reservations were 1,250,000 micro-BDT each. No container restarts. A memory snapshot showed 785 MiB in the application container, 63 MiB for PostgreSQL and 7 MiB for Redis. These are samples, not peak measurements.
- Restored a pg_dump custom-format backup into an isolated database. Deleted 12 of 48 synthetic photo rows from the copy. Restoring the original backup into another empty database recovered 48 photos and 48 vectors with matching ordered content checksums, 17 policies and both test SKUs. No production data was used.
- This covers local HTTP and database recovery. The designated host, full deletion and restore procedure, combined browser/import fixtures and independent evidence remain outstanding. No main promotion or sign-off.

### Final regression checks

The full Plugent RSpec run passed with 273 examples, zero failures and one optional live smoke pending. An earlier run reported 44 failures when files were normalized during Rails reloading. A stable rerun with the 11 changed Ruby files verified against Git passed. RuboCop reported zero offenses across those files. All eight Python encoder tests passed.
