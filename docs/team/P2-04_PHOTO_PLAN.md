# P2-04 photo matching and P2-05b Test Chat plan

> Historical photo design. Advanced photo work is deferred. [Current status and evidence](STATUS.md#start-here)

December 9, 2026 · Design for Orion's approval

## Starting choice

Start with **local CLIP image embeddings and exact PostgreSQL search** for a two-shop, synthetic-photo pilot. Rails keeps ownership of shop scope, current facts, and the final reply. Run the encoder privately on the same machine through a bounded worker interface, with one in-flight image task per worker to start. Pin the model files and preprocessing version. Benchmark CPU time and peak memory before selecting the production worker. No model was downloaded, installed or benchmarked during this planning run.

1. Use an exact SKU supplied by the buyer or a verified linked product as a direct catalogue lookup. Confirm current visibility and shop access. Treat any OCR text as a candidate SKU and verify it against the catalogue first. OCR is optional later.
2. For an eligible image, create a numeric fingerprint using the same encoder and preprocessing as the approved catalogue photos. Search only the current shop’s visible, searchable items with current approved images.
3. Deduplicate by product, retain up to three candidates and ask the buyer to confirm. Recheck product status, location in the catalogue, price, availability and variant before building cards. A photo cannot establish size, stock or the exact variant.
4. If the best score is too weak, ask for a clearer photo or an item name or SKU. If several results are genuinely close, present the shortlisted choices explicitly as possible matches. If the encoder or storage fails, keep SKU/name lookup available. Preserve the existing handoff and safety priority.

Owner Test Chat can prove the local result, source panel, permissions, no-match behavior and reset. Real Meta media download, attachment consent, sending cards and staff handoff belong to Phase 3. [Main SRS FR-13, FR-18–20, FR-25 and FR-27](<../../plan/Plugent Main SRS by Team Pointfex.md>)

## Encoder and cost comparison

| Option | Verified details | Decision |
| --- | --- | --- |
| Local OpenAI CLIP ViT-B/32 | `openai/clip-vit-base-patch32`, image encoder with 512-dimensional projected vectors. OpenAI’s original CLIP release is MIT. Verify the exact packaged weights and runtime notices before distribution. No per-image API charge, while CPU, storage and operations have a cost. [Model configuration](https://huggingface.co/openai/clip-vit-base-patch32/blob/main/config.json) · [Original license](https://github.com/openai/CLIP/blob/main/LICENSE) | Start here on fictional pilot images. Measure duplicate confusion, latency and RAM. |
| Gemini Embedding 2 | Stable `gemini-embedding-2` supports image input and 128–3072 output dimensions, with 768, 1536 and 3072 recommended. Google lists free image inputs subject to quota and about USD 0.00012 per image at the paid standard rate. The free terms allow product improvement and possible human review. Paid terms still describe limited safety logging. [Model and pricing](https://aistudio.google.com/docs/models/gemini-embedding-2) · [Data terms](https://aistudio.google.com/docs/terms) | Synthetic comparison only after approval. Real buyer images need separate approval of provider terms, region and deletion. Active project quota is unverified. If testing with the existing index type, start with 768 dimensions and keep the two model indexes separate. |

At the December 9 Bangladesh Bank weighted average of **৳124.61/USD**, a paid Gemini embedding estimate is **৳0.01495 per image**. The 48 reference images below would cost about **৳0.72** to index. Replacing one reference or processing one shopper photo would each cost about **৳0.015** at one embed per image. Local CLIP has **৳0 API charges** for all three operations. These are embedding-only estimates and exclude hosting, storage, network, retries and taxes. No billing or quota change was made. [Bangladesh Bank exchange-rate reference](https://www.bb.org.bd/en/index.php/econdata/exchangerate)

## Current database and search design

Follow the [canonical architecture](ARCHITECTURE_OVERVIEW.md) for encoder contracts, shadow evaluations and rollout. The ranking and stock changes are T5 and T6 in [next tickets](OPEN_ISSUES.md#next-tickets-in-dependency-order). Keep exact PostgreSQL ranking until host measurements and the independent evaluation justify a change.

Read-only inspection of the local synthetic database reported PostgreSQL **16.16**, installed pgvector **0.8.7**, pg_trgm **1.6**, and available **HNSW and IVFFlat** index methods. The implemented photo rows carry versioned embeddings. This plan keeps the independent evaluation and target-host performance checks open. Start with exact cosine ranking against the eligible rows for each small shop. Measure the query plan and p95 at 48 references, 1,000 per shop and the expected pilot peak before considering HNSW. Approximate search must pass the same isolation and recall gates. [pgvector search and filtering](https://github.com/pgvector/pgvector#filtering)

Keep account_id, catalogue image ID, content digest, embedding model/version, preprocessing version, dimensions and status with each vector. Use PostgreSQL RLS and the restricted runtime role. Resolve the shop from the authorized preview or channel binding. Apply the scope to rows before returning candidates and rejoin to current catalogue records before display. Key cache entries and content digests by shop, so repeated uploads in another shop do not reveal a shared match. Collapse multiple reference photos of one item to one card. Log candidate rank, selected product IDs scoped to the shop, model and duration. Keep raw bytes, external signed links and buyer identity out of match logs.

## Upload, retention, deletion and index updates

- Owner can approve or replace catalogue reference photos. Owner Test Chat can submit its own synthetic query. Buyer photo handling will require the Phase 3 conversation binding and authorized staff access. Propose JPEG, PNG and WebP, at most 5 MiB and 16 megapixels after decode. Validate signatures and decode with resource limits. Reject malformed, animated and unsupported files. Remove EXIF/GPS and normalize orientation before embedding. Keep original transport bytes out of logs and queue arguments.
- Use private storage with an account check and an expiring link. Propose links valid for five minutes, single-purpose object identifiers, and no public cache. Keep the temporary shopper image in an expiring private store outside long-lived catalogue backups. Delete the working bytes and query vector after a completed turn, with a 24-hour sweep as a backstop. Do not put query images in the catalogue or into provider free-tier requests with real buyer content.
- NFR-10 says “Photos and files only through expiring links; deletion request completed within 7 days.” Include the original, resized copies, derived vectors, temporary files, queued references and caches in the deletion inventory. Revoke access first and complete deletion and verification within seven days. For existing recoverable backups, track expiry, store a deletion receipt without raw buyer data and gate restores until deletion events have been replayed. A restore alone does not erase bytes in backup media. Require exclusion, verified erasure or backup expiry within the deadline for any remaining buyer copy. The current deployment has no demonstrated seven-day photo or backup deletion guarantee. [SRS NFR-10 and TC-19](<../../plan/Plugent Main SRS by Team Pointfex.md>)
- Add or replace queues a versioned index job after the catalogue write succeeds. Hide, archive or delete makes the item ineligible immediately through live catalogue filtering. Remove obsolete vectors as follow-up cleanup. Retry by account, image ID, content digest and model generation. On completion, verify all four before committing the vector. Reconcile missed jobs and report stale entries. On model changes, build a second generation and switch the per-shop active version only after validation. Never mix dimensions or compare embeddings from different encoders.

## Exact fixture checklist for Orion

Prepare 24 fictional products across two shops, 12 per shop. Include shirts, jackets, kurtas or similar items with deliberately similar colors and styles. Use identical product-code labels for at least one pair across the two shops. Give every product two approved reference photos, front and alternate view. This makes **48 indexed references**.

- Tuning: two independently captured positive photos per product (**48**) and **60** negatives. Include unrelated objects, near-lookalikes, screenshots and images available only in the other shop. Use this set to select a minimum similarity threshold and the gap required to single out a top choice.
- Final photo evaluation: five new positives per product (**120**), covering different angle, lighting, background, tight crop and a customer-style screenshot. Add **120** other negatives, with 40 unrelated items, 40 close but unavailable or absent lookalikes, and 40 other-shop-only items. Keep additional marked-hidden, archived, removed-photo, duplicate-reference and malformed-input probes outside these two headline metrics.
- Put reference, tune and final photos in separate folders, divided by fictional shop and SKU or negative group. Keep a manifest with case ID, query file, expected shop, acceptable SKU list, scenario and split. Use distinct captures or source images between tune and final. Avoid faces, real order photos and personal identifiers. Keep the independent text holdout untouched.

Report **known-product top-three recall** as positives with an acceptable eligible SKU displayed in the shortlist divided by all known positives. Report **false acceptance** as negatives for which Plugent displays an eligible-looking match divided by all negatives. Proposed initial gates are recall ≥85% and false acceptance ≤5%, with separate zero cross-shop, hidden, removed-image and unsupported-price/stock assertions. Show raw counts, rank 1/2/3, no-match reasons, per-shop and per-scenario breakdown, and 95% Wilson intervals. Repeated angles of one SKU share a source, so also report uncertainty by resampling by SKU and by negative source group when groups are large enough. An interval that crosses the target means the point estimate has limited certainty. Freeze thresholds and preprocessing before the final photo run. Measure upload, decode, embed, search and end-to-end latency separately, with cost and failure rates.

## P2-05b exit tests

| Feature | Observable pass |
| --- | --- |
| Private photo upload | Owner uploads valid fixture at desktop and 360 px. Corrupt, oversized and unsupported files fail cleanly. Cross-shop and expired links return no bytes. |
| Product cards | The same image is tested in two shops. Up to three current candidates appear, with honest confidence wording, fresh prices and stock, and source references. A low-score negative gets a no-match reply. |
| Assistant on/off | Turning it off blocks new matching before provider or worker work. If disabled mid-turn, recheck before displaying results. Simulate encoder failure and verify SKU/name fallback. |
| Photo removal and deletion | Remove or replace a photo during indexing and verify it cannot appear in results. Test a buyer deletion request across original, derivatives, vector, queued work, signed links, and restore. Show seven-day evidence or record the blocker. |

After approval, build P2-04 and P2-05b, then run P2-06 acceptance across text, photos, rollback, provider fallback and tenant isolation. This plan is not acceptance evidence.
