# Public photo benchmark — December 11, 2026

**Failed. Phase 2 photo quality is not acceptance-ready.** The local application, isolation, lifecycle and load checks pass, but they do not establish visual accuracy. This result supersedes the earlier readiness wording in the acceptance packet.

## Frozen run

| Field | Value |
| --- | --- |
| Application commit | `53071a5f0e486437dbfd01867aff48950a67b333` |
| Branch | `naim/local-phase2-setup-20261211` |
| Rails and Sidekiq image | `sha256:2842a9afb759e166e9912d09c167eda71070c1fb22135a53c7f1ee88ffde1213` |
| Encoder image | `sha256:921b6533720021bf77d66172a5654e9b464a03ded511273f903dd85b974fc1a2` |
| Model SHA-256 | `e8518f8b64e5abdd0bdb44e336a4e1367f48803c5a60462baea32dc0d18a2fd7` |
| Embedding version | `clip-vit-b32-e8518f8b-center-v1` |
| Dataset selection SHA-256 | `12ac9341dc578e2a7a9c3fbb60dcbc12a5cb14107d66f3ab2752cd529c471361` |
| Catalogue/reference/variant snapshot digest | `ffcaa3acb24c96719a4a8911fb93bddf46bb534ab29f54f3d7b332fe43573f6b` |
| Thresholds | Minimum `0.77`, caption-colour corroborated `0.67`, close gap `0.04`, maximum three cards |
| Local target | Compose `plugent-naim-phase2`, PostgreSQL on this PC, dashboard `http://127.0.0.1:3310` |

The inputs come from [Amazon Berkeley Objects](https://amazon-berkeley-objects.s3.amazonaws.com/index.html), under the source's CC BY 4.0 release. Credit for images goes to Amazon.com; dataset/archive credit goes to Matthieu Guillaumin, Thomas Dideriksen, Kenan Deng, Himanshu Arora, Jasmine Collins and Jitendra Malik. The downloaded archive license and attribution accompany the external evidence. No endorsement is implied.

Before any scoring, products were sorted by SHA-256 of a fixed seed plus product ID. Sixty products with at least four distinct image IDs supplied two references and two query views each. Another 120 products supplied negative queries. Selection used source metadata, never model scores. All 240 query byte hashes are unique and disjoint from the 120 reference hashes. The 360 official small JPEGs total 2,664,619 bytes.

Each of three fictional shops held 20 products and 40 references. Normal Sidekiq indexed and processed the inputs. Sixty separate fictional Owner sessions were provisioned locally and validated through `/api/v1/profile`; the private runner adaptation only reused those sessions. Upload, polling and scoring used the committed HTTP runner logic. Each Owner sent four turns and each shop used 80 photos, respecting the unchanged five-turn/minute and 100-photo/day defaults. No inline jobs, mocked encoder, caption/SKU shortcut or provider inference was used.

## Result

| Metric | Observed | Required |
| --- | --- | --- |
| Positive top-three hits | **79/120 (65.83%)** | At least 102/120 |
| Negative false acceptances | **84/120 (70%)** | At most 6/120 |
| Invalid returned candidates | **0** | Zero |
| End-to-end median / p95 | 1,189 / 2,002 ms | Reported separately from accuracy |
| Runner exit | **1** | Zero only for a passed gate |

The 95% Wilson intervals are 56.97–73.71% for recall and 61.28–77.47% for false acceptance. Zero invalid candidates means that returned SKUs stayed within the frozen shop allowlists, with at most three distinct cards; it does not mean those suggestions matched the query. Hidden/removal/role checks have separate lifecycle and browser evidence.

[All per-case results](public-photo-benchmark-20261211/results.jsonl) · [Sanitized run receipt](public-photo-benchmark-20261211/receipt.json). These files contain fictional case/SKU identifiers and measured outcomes, with no login credentials or query image bytes.

This is a public catalogue-view engineering stress test. Product labels are metadata-derived and references have no independent merchant approval. These 120 negatives do not implement the formal 40 unrelated / 40 lookalike / 40 wrong-shop split. The run therefore cannot replace customer-domain acceptance. Its large observed failure is sufficient to withhold photo readiness; the thresholds and failed result remain preserved.

## Engineering checks and attempted improvements

- Bulk indexing exposed a real connection-backlog defect: 64 of 120 references indexed initially. After the bounded-backlog fix, the normal worker recovered all remaining 56, reaching 120/120. The socket regression fails against the original server and passes with the fix. Model bytes, preprocessing and accuracy thresholds were unchanged.
- Desktop and 360px browser checks passed on the scored candidate: current prices/sources, foreign and Staff denial, settings updates, no-match, payment handoff, reset, and no external browser requests or live sends.
- During photo scoring, 50 concurrent text conversations completed all 100 turns. Mean first reply was 1,827 ms, p50 1,630 ms, p95 2,907 ms; all 100 finished within 30 seconds. The 100 observed worker queue waits averaged 240.68 ms, p95 848.58 ms, maximum 921.63 ms. Ten memory samples were saved; they are sampled observations, not continuous maxima.
- A separate real-clock expiry check on the preceding application commit observed both photo metadata and payload expire naturally after 305 seconds. A saved original row could not recover the photo. The later commit only changed the encoder connection backlog and documentation.
- Separate, image-ID/byte-disjoint development data compared DINOv2 Small, whole-image letterboxing, score-margin/corroboration rules and CLIP/DINO score fusion. No tested configuration met both accuracy requirements. For example, DINOv2 on distinct turntable views found 104/120 with 11 false acceptances at 0.70; raising the threshold to 0.80 reduced these to 94 and five. The best tested fusion satisfying the false-acceptance gate found 96/120. **None of these experimental models or parameters was installed in the application.** The original failed benchmark was not rescored or used for calibration.

## Reproduce and inspect

The dependency-free preparation tool downloads only public metadata, its license and the selected images. It rejects output inside the checkout and reproduces the exact selection digest above:

```bash
python3 -B plan/phase-2-acceptance/prepare_public_photos.py \
  --output "$HOME/.local/state/plugent-public-photo-reproduction"
```

Reproduction was checked against the original byte-identical selection in separate scratch storage. This command does not authenticate, seed shops, score or tune the frozen set. Preserve this failed result; evaluate future fixes on a separately frozen, representative dataset.

On this PC, complete sanitized receipts, selection, catalogue freeze, per-case JSONL, images, attribution and the visual review are outside Git at:

`~/.local/state/plugent-phase2-acceptance/53071a5f0e486437dbfd01867aff48950a67b333/public-photo-benchmark/`

The evidence copy excludes session tokens and passwords. Private provisioning/session material remains outside Git and outside that evidence directory.

## Remaining work

Visual retrieval needs further development and fresh validation; a threshold change or an unproven encoder swap does not close this failure. Establish representative product/reference coverage, distinguish actual object views from packaging/instruction images, and evaluate a stronger identity-verification or trained retrieval approach on separate development data before freezing another final run. Bangla-speaking review and local deployment-owner recovery/retention review also remain unsigned. No GitHub issues were created.
