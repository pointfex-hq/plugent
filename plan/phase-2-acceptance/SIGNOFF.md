# Phase 2 acceptance decision

Decision: **PENDING**

Complete this record after reviewing evidence. Do not infer approval from preflight, build success or historical test results.

| Freeze field | Recorded value |
| --- | --- |
| Full candidate Git SHA | Pending preflight receipt |
| Rails / Sidekiq image ID | Pending preflight receipt |
| Encoder image and model checksum | Pending preflight receipt |
| Catalogue, reference and variant revisions/checksums | Pending reviewer freeze |
| Deployment host and service identifiers | Pending deployment owner |
| Preflight receipt and run timestamp | Pending reviewer receipt |

| Gate | Required evidence | Reviewer / date | Decision |
| --- | --- | --- | --- |
| Engineering | Current ordinary and focused regressions, browser/roles/isolation, photo lifecycle and lint disposition | Unassigned | Pending independent review |
| Visual accuracy | 120 positives / 120 negatives, at least 102 top-three hits, at most six false acceptances, zero invalid candidates | Unassigned | Pending dataset and reviewer |
| Language | Bangla-speaking review plus fresh two-turn corrections, missing data and handoff cases | Unassigned | Pending reviewer |
| Host and recovery | Normal-worker load, queue/memory/restarts, actual backup/deletion/restore and seven-day policy | Unassigned | Pending deployment owner |
| Optional provider pilot | Active quota/billing/data controls, key rotation, measured gain and rollback | Unassigned | Separate decision; disabled for customers pending approval |

Product/deployment owner's final decision, rationale and date: **Pending**.

Open deviations and their owners: link the actual evidence and disposition here. A failed gate needs a fix and an appropriate rerun; a missing gate needs the named input and reviewer.
