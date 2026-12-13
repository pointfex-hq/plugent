# Run the local photo pilot

> Optional development use only. Keep reviewer images separate. [Current status and evidence](STATUS.md#start-here)

The model service is optional. Keep it on the same internal Docker network as Rails and Sidekiq, without a published port. The browser uses the existing authenticated Test Chat routes. Photos are never sent to Gemini. Unset `PLUGENT_PHOTO_ENCODER_URL` in both Rails and Sidekiq to disable new photo uploads. Text Test Chat remains available.

Inference uses the existing per-preview-owner rate limit and a separate daily budget per shop. `PLUGENT_PHOTO_DAILY_LIMIT` defaults to 100 attempts, with days counted in Bangladesh time. A verified SKU lookup bypasses image inference. The Owner-facing usage panel shows attempts, reserved model budget, and the preview limit.

Build `docker build -t plugent-photo-encoder:phase2 PlugentBrain/docker/plugent-photo`. Download the pinned [CLIP vision encoder](https://huggingface.co/inference4j/clip-vit-base-patch32/blob/88fd91c/vision_model.onnx) outside the checkout. Verify SHA-256 `e8518f8b64e5abdd0bdb44e336a4e1367f48803c5a60462baea32dc0d18a2fd7`. Copy it to `/model/vision_model.onnx` in a private Docker volume. The worker verifies that hash on startup and the volume mounts read-only. Use `PlugentBrain/docker/plugent-photo/compose.local.yaml` with the isolated local stack and set `PLUGENT_PHOTO_MODEL_VOLUME` to that volume's name. The original [OpenAI CLIP license](https://github.com/openai/CLIP/blob/main/LICENSE) and conversion notice belong with any packaged model distribution.

Run the normal Rails migrations as the migration role. In addition to the existing Phase 1 grants, grant the non-owner runtime role update access to the four derived columns below. Substitute the actual restricted role if it differs from the isolated sandbox's role.

```sql
GRANT UPDATE (photo_embedding, photo_embedding_version, photo_embedding_digest, updated_at)
ON plugent.catalogue_images TO gate1_runtime;
```

New catalogue photo uploads enqueue indexing after persistence. Existing images need to be indexed explicitly when enabling photos for an existing shop or changing encoder versions. Use the same job with the shop ID, a current Owner's user ID, and the approved image ID. The worker rechecks access and inventory eligibility. Hidden or archived products are excluded from matching at query time, and deleting the photo row deletes its derived vector.

When upgrading photo matching, rebuild the encoder image before starting the matching Rails and Sidekiq versions. The current preprocessing version is `clip-vit-b32-e8518f8b-center-white-v3`: transparent pixels are composited onto white before encoding, and spatial channel standard deviation must exceed 0.5 on the 8-bit scale. This excludes flat backgrounds with sparse codec artifacts while retaining a low-contrast content control. The model binary and 512-dimensional projection are unchanged, but **all existing reference images must be reindexed**, including experimental v2 images, with `Plugent::IndexCataloguePhotoJob` for this generation. Old-version vectors are excluded until that work completes; keep SKU/name lookup available during the change. Rebuilding a derived index does not alter the stored reference bytes.

The private encoder's query route compares the center and up to nine overlapping views, discarding uninformative crops before inference. An all-blank query returns an empty feature list; Rails returns `photo_no_match` without a catalogue lookup or a colour-balanced retry. A blank reference cannot produce a new index vector. For other no-match inputs, the matcher can still request a second set with balanced colour and wider crops. This content guard does not establish the separate photo accuracy gate.

The encoder accepts up to 32 pending TCP connections while its single inference handler is busy. This accommodates the normal ten-worker indexing burst without the original five-connection backlog's connect-timeout retries. It does not add parallel inference or extend the Rails deadlines. Run its socket regression in the encoder image with this directory mounted read-only: `python -m unittest test_encoder_server` from `docker/plugent-photo`.

Photo payloads and their captions expire after five minutes. Set `PLUGENT_PREVIEW_PHOTO_REDIS_URL` to a separate internal Redis service with snapshotting and AOF disabled. The local Compose override starts this service with a temporary filesystem and no published port. Rails rejects photo payload storage when that endpoint is absent, points at the queue host and port, or reports persistence enabled. The worker deletes the payload when it claims a turn; cancellation also deletes the pending payload. The durable queue store contains only preview metadata.

The photo override also mounts Rails and Sidekiq `/tmp` on bounded memory-backed storage (128 MiB per container), so multipart upload scratch files do not use the container's writable disk layer. Temporary preview conversation metadata expires after 30 minutes; live conversation takeover state still requires an explicit transition.

Exclude the volatile service from all backup jobs. On recovery, start it empty if it was lost. A restored queued turn with missing payload requests another photo or a name/SKU. Before accepting real buyer data, the deployment owner must verify this backup policy and retire any legacy queue backups that may contain encrypted inline photo bytes from older revisions. The runtime no longer decrypts legacy inline payloads. Keep pilot data fictional.

## Rehearse the seven-day deletion rule before using real buyer photos

NFR-10 requires deletion requests completed within seven days. TC-19 requires a deletion and backup restore check. This procedure covers the Phase 2 Owner Test Chat photo path. Run it with fictional data on an isolated network and keep any recovered service disconnected from users during the checks. [SRS](<../../plan/Plugent Main SRS by Team Pointfex.md>)

1. Inventory the copies the target deployment can create. Check upload temporary files, any proxy or encoder logs and traces, derived vectors, queued jobs, caches, host or volume snapshots, and backup replicas. The current matcher uses a buyer query vector in memory and searches persisted catalogue reference vectors. Confirm that a deployment operator has excluded the temporary photo store and upload scratch space from backups.
2. Queue separate synthetic turns for cancellation, worker consumption, and expiry. Check that the volatile store contains the expected photos and captions and that its keys have a five-minute TTL. While the turns are pending, take a durable queue snapshot with an unrelated control key. Record the app revision, snapshot checksum, and capture time.
3. Cancel the first turn and verify that the live preview is unavailable and the raw payload and caption are gone. Consume the second once and verify a second read cannot recover it. Leave the third to expire on its normal schedule. Record times and outcomes without keeping buyer data in the evidence.
4. Restore the pre-deletion snapshot into fresh, isolated infrastructure with an empty temporary photo service. Verify the unrelated control key and pending metadata return, and that each restored turn cannot retrieve its image or caption. Verify that expired metadata remains expired. In target staging, use the real backup jobs and verify actual upload, worker and logging paths as well.
5. Check older backup generations before enabling uploads. If any recoverable legacy backup contains buyer photo data, isolate it and arrange verified erasure or expiry within the applicable seven-day deadline. Keep a deletion receipt and restore gate. Reapply outstanding deletions before reopening restored services. An application worker refusing to decode old data does not delete that data from backup storage.

Track B and the deployment owner record the target-environment evidence and name the operator responsible for deletion receipts, backup expiry and approving restores. Keep independent photo accuracy as a separate sign-off.

[Clean staging rehearsal with the real upload and backups](P2_PHOTO_STAGING_RESTORE.md)
