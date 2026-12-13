# Phase 2 engineering checks · 14 December 2026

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
