# Run the local photo pilot

The model service is optional. Keep it on the same internal Docker network as Rails and Sidekiq, without a published port. The browser uses the existing authenticated Test Chat routes. Photos are never sent to Gemini. Unset `PLUGENT_PHOTO_ENCODER_URL` in both Rails and Sidekiq to disable new photo uploads. Text Test Chat remains available.

Inference uses the existing per-preview-owner rate limit and a separate daily budget per shop. `PLUGENT_PHOTO_DAILY_LIMIT` defaults to 100 attempts, with days counted in Bangladesh time. A verified SKU lookup bypasses image inference. An Owner-facing usage view is still pending.

Build `docker build -t plugent-photo-encoder:phase2 PlugentBrain/docker/plugent-photo`. Download the pinned [CLIP vision encoder](https://huggingface.co/inference4j/clip-vit-base-patch32/blob/88fd91c/vision_model.onnx) outside the checkout. Verify SHA-256 `e8518f8b64e5abdd0bdb44e336a4e1367f48803c5a60462baea32dc0d18a2fd7`. Copy it to `/model/vision_model.onnx` in a private Docker volume. The worker verifies that hash on startup and the volume mounts read-only. Use `PlugentBrain/docker/plugent-photo/compose.local.yaml` with the isolated local stack and set `PLUGENT_PHOTO_MODEL_VOLUME` to that volume's name. The original [OpenAI CLIP license](https://github.com/openai/CLIP/blob/main/LICENSE) and conversion notice belong with any packaged model distribution.

Run the normal Rails migrations as the migration role. In addition to the existing Phase 1 grants, grant the non-owner runtime role update access to the four derived columns below. Substitute the actual restricted role if it differs from the isolated sandbox's role.

```sql
GRANT UPDATE (photo_embedding, photo_embedding_version, photo_embedding_digest, updated_at)
ON plugent.catalogue_images TO gate1_runtime;
```

New catalogue photo uploads enqueue indexing after persistence. Existing images need to be indexed explicitly when enabling photos for an existing shop or changing encoder versions. Use the same job with the shop ID, a current Owner's user ID, and the approved image ID. The worker rechecks access and inventory eligibility. Hidden or archived products are excluded from matching at query time, and deleting the photo row deletes its derived vector.

When upgrading photo matching, rebuild the encoder image before starting the matching Rails and Sidekiq versions. The existing reference encoder and vector version are unchanged, so these upgrades do not require rebuilding the catalogue index. The private encoder's query route compares the center and up to nine overlapping views. The Rails matcher requests a second set with balanced colour and wider crops only when the first set gives no acceptable card.

Photo payloads and their captions expire after five minutes. Set `PLUGENT_PREVIEW_PHOTO_REDIS_URL` to a separate internal Redis service with snapshotting and AOF disabled. The local Compose override starts this service with a temporary filesystem and no published port. Rails rejects photo payload storage when that endpoint is absent, points at the queue host and port, or reports persistence enabled. The worker deletes the payload when it claims a turn; cancellation also deletes the pending payload. The durable queue store contains only preview metadata.

Exclude the volatile service from all backup jobs. On recovery, start it empty if it was lost. A restored queued turn with missing payload requests another photo or a name/SKU. Before accepting real buyer data, the deployment owner must verify this backup policy and retire any legacy queue backups that may contain encrypted inline photo bytes from older revisions. The runtime no longer decrypts legacy inline payloads. Keep pilot data fictional.
