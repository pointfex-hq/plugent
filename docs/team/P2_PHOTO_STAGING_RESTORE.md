# Phase 2 staging photo deletion and restore

December 10, 2026. This rehearsal covers the Owner Test Chat buyer-photo preview and the seven-day deletion requirement in NFR-10 and TC-19. It exercised the HTTP upload and delete routes, actual queued jobs, and backup recovery. It used generated colour-block PNGs, fictional accounts, and disposable local staging projects. [SRS](<../../plan/Plugent Main SRS by Team Pointfex.md>) · [Operator checklist](P2_PHOTO_LOCAL_RUN.md)

## Setup and backup procedure

- Rails ran in production mode using the minified image built at `b7a2772`. The text service overlays and, in the clean rerun, the photo log filter were mounted read-only from the working tree. Concurrent text edits were present during the rerun. The production image was not rebuilt for this rehearsal. PostgreSQL 16 with pgvector was freshly migrated in the source stack. Rails and Sidekiq used a restricted database role. The recovery stack started with a fresh database and that role, then loaded the backup and its permissions.
- The staging stacks used separate stores for the durable queue and temporary photo bytes. The latter had no Redis persistence, host port, or backup. Rails upload scratch space was memory-backed. The only shared data was the read-only encoder model. There were no public ports, customer data, or external providers.
- Sign in with a fictional Owner, leave Sidekiq off, and submit two authenticated multipart uploads to `POST /api/v1/accounts/:account_id/plugent/test_chat/turns` with different sentinel captions. Confirm both are queued. Capture the live queue RDB using Redis `SAVE`, a PostgreSQL custom dump with `pg_dump -Fc -Z 0`, and a tar archive of the local Active Storage directory. Keep the backup set out of Git.
- Delete one turn through the HTTP route and activate Sidekiq to process the other. In recovery, use `pg_restore --exit-on-error`, the captured Redis RDB, and the storage tar. Start with an empty temporary photo store and leave Sidekiq paused until the applicable deletion has been replayed. Check routes again after the worker starts.

## Original run and issue found

The upload, cancellation, actual worker and backup restore assertions passed. The log assertion failed. Rails logged the multipart upload object's original filename and temporary path even though it masked the caption. The fix adds the exact photo field to Rails' parameter filter. Existing log archives can still contain those older filename and path records and are part of the deployment review. [Request log filter](../../PlugentBrain/config/initializers/filter_parameter_logging.rb)

## Clean rerun backup inventory

The rerun used the redaction fix in `dd3a39b`. This table identifies the pre-deletion backup set. The files and credentials stay in the local rehearsal directory outside Git.

| Backup | Bytes | SHA-256 |
| --- | ---: | --- |
| Redis queue RDB | 4,254 | `63458a8427bbebcb07423cd07e8ccc142e5494a1706de0844f3666a9c7936867` |
| PostgreSQL custom dump | 584,589 | `5b640b7a00ff567ca0d9b1a1db5f924d56b1e41b645b7c275484521795e662df` |
| Local Active Storage tar | 2,560 | `63d2ef530eeeb42b677f342aaf055cf634ac6c138f93acd6c0eae4829e3b0045` |

The first setup request used the wrong route and received HTTP 404. The harness was corrected to use `test_chat/turns`. When Docker reported no unused default network blocks for the second recovery stack, only the first rehearsal's stopped containers and networks were removed. Its backup files and Docker named volumes were preserved.

## Clean rerun results

| Check | Result |
| --- | --- |
| Real multipart upload and backups | Two uploads returned HTTP 202 and generated Sidekiq jobs. Both were present in the volatile store while pending. PostgreSQL had zero catalogue-image and Active Storage blob rows. No Rack multipart files remained in Rails scratch space after the requests. |
| Live delete and worker | The delete route returned 204. The cancelled preview returned 404 and its photo disappeared from the temporary store. Sidekiq completed the second upload as `photo_no_match` through the local encoder and the temporary store was then empty. |
| Backup recovery and deletion replay | A separate recovery stack restored the fictional Owner and could sign in. The local-storage marker and two pending turn records came back. The fresh temporary store was empty and the recovered database still had zero catalogue-image and blob rows. Replaying the known cancellation returned 204 and a follow-up read returned 404 before the recovery worker was started. |
| Log privacy | The original run logged the synthetic filename and temporary path twice. During the clean rerun, both production-mode Rails requests logged a filtered photo field. The inspected Rails logs contained neither synthetic filename nor caption. Log retention on the target host remains untested. |
| Final recovery worker | Before the fix, both recovered jobs returned `photo_expired` with a clarification and no cards. The post-fix recovery reached deletion replay, then HTTP requests and Docker log and stop commands stalled. D: had roughly 174 MiB free at the time. The outstanding worker and post-worker deletion checks were moved to the focused follow-up below. |

The backup was taken while both turns were pending. Restoring that queue brought back the cancelled turn record. Replaying the deletion before opening the recovered stack is necessary even though the backup cannot recover the photo or caption.

## Docker recovery and restored-worker follow-up

Docker Desktop's normal restart timed out. The Docker WSL distribution and the stuck Desktop processes were stopped and Desktop was relaunched. Docker Engine 29.9.3 responded again. D: recovered from about 141 MiB to about 5.3 GiB free after recovery and moving one archived crash-evidence copy to C:. The copied file's SHA-256 matched before the source copy was removed. The move did not involve Docker's active disk, volumes, or backups.

The earlier Redis snapshot's preview records had already expired. This follow-up generated two fresh synthetic multipart uploads and took another Redis, PostgreSQL, and local-storage backup while both turns were pending. It stopped the source stack after cancellation, then restored into a separate recovery stack with fresh temporary photo storage. The recovery test did not need the encoder because the restored jobs had no photo bytes to encode.

| Backup | Bytes | SHA-256 |
| --- | ---: | --- |
| Redis queue RDB | 5,560 | `5ff1309240191d4834332727cef8020cc48574139a668afef004aea24bccff7f` |
| PostgreSQL custom dump | 583,770 | `bccbd3c34ddc27084b3efc13296f5db96d64f7a558f3972c1de557dca68848b8` |
| Local Active Storage tar | 2,560 | `04ab1d498610401ad1f4dc55530dfa34e1f64eb2fc0d9c2d833cd34bd9327d0c` |

The real restored Sidekiq job completed with outcome `clarify`, reason `photo_expired`, and no product cards. The authenticated API returned this reply:

> I’m the AI assistant for Fictional Photo Staging Shop. I couldn’t find a reliable match. Which item in the photo do you mean? Send its name, SKU, or a closer photo.

The other turn returned HTTP 404 after its deletion was replayed and again after the restored worker processed the queue. Both local recovery checks passed.

## What the team must approve before real buyer photos

| Owner | Evidence to provide |
| --- | --- |
| Track B and deployment owner | Confirm the selected host excludes volatile Redis and request scratch space from backups. Run the same restore with the real backup jobs, storage backend, reverse proxy and logging stack. Verify that rotated logs and diagnostics follow the deletion policy. |
| Deployment owner | Inventory legacy backups and logs, including replicas. Verify erasure or expiry of any recoverable buyer photos or captions within seven days. Assign an operator to record deletion receipts and replay pending deletions before a restored system can serve users. The local test replayed a known deletion manually. |
| Independent photo reviewer | Collect and score the approved photo set using the frozen catalogue and thresholds. Record at least 85% top-three recall, at most 5% false acceptance, and zero cross-shop or ineligible products. This rehearsal used two generated uploads to test privacy, with no independent photo scoring. |

This rehearsal verified local storage and application backups. Managed database restores, object-storage versions, host snapshots, and external logging retention still require the chosen deployment's evidence. The reserved evaluations, Gate 1 and Phase 3 were untouched.
