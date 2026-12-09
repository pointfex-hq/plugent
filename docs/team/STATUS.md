# Team status

Read this page, [Architecture](ARCHITECTURE_OVERVIEW.md), [Run locally](HOW_TO_RUN.md), then your [track handoff](ROLE_HANDOFFS.md). Use the [main SRS](<../../plan/Plugent Main SRS by Team Pointfex.md>) for acceptance and the [team workflow](../../plan/team-workflow.md) for review.

| Phase or ticket | Status and evidence |
| --- | --- |
| Gate 1 / P1-01–P1-04 | Source and runtime checks passed locally. Independent run on `f498779` and official Go are still open. Contract decisions remain with tracks A–D. [Decision](../../plan/gate-1/GO-NO-GO.md) · [Sign-off](../../plan/gate-1/API-DB-SIGNOFF.md) |
| P1-05 | Meta test setup remains a team task. [Phase 1 plan](../../plan/01-foundation.md) |
| P1-06–P1-09 | Local tenant isolation, catalogue create/list and browser demo verified. `298bfec`, `ffc40f3`, `ab104dc`. [Evidence](../../plan/evidence/phase1-progress.md) |
| P1-10–P1-13 | Local details, private images, variants, six templates, saved setup and Bangla CSV verified. `8c7012b`, `55e6296`. [Evidence](../../plan/evidence/phase1-progress.md) |
| P1-14–P1-15 | Local desktop/360 px, development build and restore passed. Staging, further browser coverage and team release sign-off remain. `81e4de8`. [Evidence](../../plan/evidence/phase1-progress.md) |
| P2-01–P2-02 | Contract, review fixtures, fee settings and tenant-scoped retrieval established. `de05404`, `b3b2f30`. [Contract and preflight](../P2-01_TEST_CHAT_CONTRACT.md) |
| P2-03 | Grounded text service and catalogue lookups implemented. Base `d329b2d`, follow-up `bdfb401`. Frozen review 152/152, paraphrases 100/100, used holdout 28/36. Wording, phone/abuse and quota follow-ups are pending. [Results](../P2-03_FOLLOWUP_REVIEW.md) |
| P2-04–P2-06 | Text and Photo Test Chat work locally. Independent photo accuracy and hosting privacy sign-off are pending. [Test Chat evidence](TEST_CHAT.md) · [Staging restore](P2_PHOTO_STAGING_RESTORE.md) |
| Phase 3 | Live Meta channels, staff notification and actual takeover remain. [Phase 3](../../plan/03-meta-inbox-handoff.md) |
| Phase 4 | Orders, bookings, receipts and pilot remain. [Phase 4](../../plan/04-orders-pilot.md) |

Phase 1 review is on `pramit/phase1-catalogue`. Phase 2 photo acceptance and staging are on `pramit/phase2-photo-acceptance`. See [open issues](OPEN_ISSUES.md) and [commit history](CHANGELOG.md) before reviewing or merging.

The wording follow-up passed all 152 review cases. See [20 fresh wording samples](WORDING_SAMPLES.md).

Phone format checks and calm abuse replies passed 12 new synthetic review cases. The original holdout stays used; the [fresh 48-case set](../P2-03_FRESH_HOLDOUT_V2.json) has not run. [Review additions](../P2-03_REVIEW_ADDITIONS.jsonl)

The [messy-message check](MESSY_REVIEW.md) passed 25 of 30 cases without changing the router after scoring.

The wording and routing follow-up passed the 30-case messy replay. The unchanged frozen review recorded 148/152 because four old coat cases expect the superseded no-match wording. [New samples](WORDING_SAMPLES.md) · [Replay notes](MESSY_REVIEW.md)


Messy v2 ran locally. DEV improved to 33/39 full passes; the locked regression set ran once and scored 7/20 full. M058 passed separately after approval. [DEV](MESSY_V2_DEV.md) · [Locked](MESSY_V2_LOCKED.md)

| Run 2 item | Status and evidence |
| --- | --- |
| P2-03 / P2-05a | Minified image and Test Chat passed at desktop and 360 px. M058 also passed separately. Targeted follow-up fixes passed focused specs. The historical locked score remains frozen. [Run 2 evidence](P2_RUN2_VERIFICATION.md) |
| P2-04 / P2-05b | Local matching and Photo Test Chat are implemented and demonstrated in both pilot shops. Independent accuracy is pending. [Photo evidence](P2_PHOTO_ACCEPTANCE.md) |
| P2-06 | Minified local build, Owner usage and limits passed. See the clean staging upload and backup evidence. Hosting privacy sign-off and independent photo acceptance remain. [Staging restore](P2_PHOTO_STAGING_RESTORE.md) |

The local photo branch passed the minified build and combined walkthrough in
both pilot shops. Independent photo accuracy, deployment backup policy approval, and the release decision remain open. [Photo checkpoint](P2_PHOTO_ACCEPTANCE.md)

Crop and colour-cue tuning improved the live development photo shortlist
from 3/8 to 8/8 positives. Wrong suggestions on the four labeled no-match
cases went from one to zero. A visual colour check subsequently rejected
both caption-free wrong-shop coat probes and preserved the eight original
matches. [Development comparison and remaining photos](P2_PHOTO_ACCEPTANCE.md)

The v3 intake has one unrelated negative photo, which both pilot shops
rejected. The six v3 catalogue slots still need verified garments and
reference photos. [v3 intake and demo checklist](P2_PHOTO_ACCEPTANCE.md)

The controlled lighting and crop batch passed all 68 development checks
after a second-pass query change. Both matching cutoffs and the independent
photo acceptance requirement remain unchanged. [Controlled rerun](P2_PHOTO_ACCEPTANCE.md)
