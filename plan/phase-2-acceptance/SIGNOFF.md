# Phase 2 acceptance decision

Decision: **NOT ACCEPTED — visual quality gate failed; independent reviews remain pending**

The last scored application candidate is `53071a5f0e486437dbfd01867aff48950a67b333`. It found 79/120 positives and falsely accepted 84/120 negatives. [Frozen evidence](../evidence/phase2-answer-quality/public-photo-benchmark-20261211.md). Later documentation changes do not close that failure; current image identities belong in their external preflight receipt.

Complete this record after reviewing evidence. Do not infer approval from preflight, build success or historical test results.

| Freeze field | Recorded value |
| --- | --- |
| Last scored candidate Git SHA | `53071a5f0e486437dbfd01867aff48950a67b333` |
| Rails / Sidekiq image ID | `sha256:2842a9afb759e166e9912d09c167eda71070c1fb22135a53c7f1ee88ffde1213` |
| Encoder image and model checksum | Image `sha256:921b6533720021bf77d66172a5654e9b464a03ded511273f903dd85b974fc1a2`; model `e8518f8b64e5abdd0bdb44e336a4e1367f48803c5a60462baea32dc0d18a2fd7` |
| Catalogue, reference and variant snapshot digest | `ffcaa3acb24c96719a4a8911fb93bddf46bb534ab29f54f3d7b332fe43573f6b`; independent approval pending |
| Local deployment target | This PC, Compose `plugent-naim-phase2`, dashboard `http://127.0.0.1:3310`; deployment-owner review unsigned |
| Scored candidate preflight | External `53071a5f0e486437dbfd01867aff48950a67b333/preflight.json`, UTC `2026-12-11T06:55:41.396687+00:00` |

| Gate | Required evidence | Reviewer / date | Decision |
| --- | --- | --- | --- |
| Engineering | Current ordinary and focused regressions, browser/roles/isolation, photo lifecycle and lint disposition | Unassigned | Pending independent review |
| Visual accuracy | 120 positives / 120 negatives, at least 102 top-three hits, at most six false acceptances, zero invalid candidates | Public engineering test, 2026-12-11; independent reviewer unassigned | **Failed: 79 hits, 84 false acceptances**; representative independent acceptance still pending |
| Language | Bangla-speaking review plus fresh two-turn corrections, missing data and handoff cases | Unassigned | Pending reviewer |
| Host and recovery | Normal-worker load, queue/memory/restarts, actual backup/deletion/restore and seven-day policy | Unassigned | Pending deployment owner |
| Optional provider pilot | Active quota/billing/data controls, key rotation, measured gain and rollback | Unassigned | Separate decision; disabled for customers pending approval |

Product/deployment owner's final decision, rationale and date: **Pending**.

Open deviations and their owners: link the actual evidence and disposition here. A failed gate needs a fix and an appropriate rerun; a missing gate needs the named input and reviewer.
