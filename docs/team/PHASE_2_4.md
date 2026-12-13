# Phase 2.4 · Owner Test Chat and Phase 2 completion

> Implementation checklist preserved from planning. #44–48 closed. Only #49 and #50 remain open in this sequence. [Current status and evidence](STATUS.md#start-here)

**14 December 2026** · [Combined candidate results and remaining checks](PHASE_2_4_EVIDENCE.md) supersede the initial work list below. Formal sign-off is pending.

Baseline **d640547** on `dev`, 13 December 2026. Member C owns preview reliability and evidence. The owner records the final decision in [#50](https://github.com/pointfex-hq/plugent/issues/50). Phase 2 is pending. Keep previews in Owner Test Chat with fictional data and no outbound delivery.

## Original starting sequence (completed)

PRs #52–56 addressed replay, cancellation, recovery, UI and diagnostic handling. The original tasks below are preserved for regression testing. Follow [the open queue](OPEN_ISSUES.md) for remaining work.

Member A and C should demonstrate [#15](https://github.com/pointfex-hq/plugent/issues/15) on real Redis before changing the shared completion boundary. Record what happens between the last database policy read and Redis acceptance. An intervening revision must suppress presentation and prevent ineligible history from influencing the next turn. Verify the current behavior before proposing a change.

## Work breakdown

Rows #44–48 describe completed implementation work. #49 and #50 retain their original acceptance criteria.

### P2.4-01 · [#44](https://github.com/pointfex-hq/plugent/issues/44) Apply current preview policy to retries and show effective controls

Start now. Coordinate policy ordering with #15.

TestChatController#create returns the stored row on duplicate POST. Only show calls PreviewPolicy.present and refreshes photo cards. TestChat.vue reads the global flag while PreviewPolicy checks the channel and environment too.

- Use one presentation path for completed POST and GET responses. Preserve HTTP contracts. Hide suppressed reply, cards, sources, handoff data and trace according to policy. Refresh eligible photo cards on replay.
- Expose effective availability and a safe reason separately from the editable global setting. Test global, channel, environment disable, revision drift, owner revocation and re-enable in Rails and Vue.
- Complete a turn, disable preview, replay the same ID and poll it. Neither response may reveal the prior answer. Verify no new execution or reservation. Repeat with a hidden photo match and two owners.

### P2.4-02 · [#45](https://github.com/pointfex-hq/plugent/issues/45) Commit handoff state only with an accepted turn

Coordinate with #15 and #17 before changing the shared completion path. Member A and C review together.

PreviewTurnJob#run_agent_turn applies waiting state before eligible_result and complete_turn. Redis already guards accepted memory in PreviewTurns. A losing turn must not change the next reply.

- Record ordering for cancellation, revision changes, stale sessions and presentation in #15. Keep the PostgreSQL recheck distinct from Redis acceptance.
- With real Redis, pause after proposing a handoff. Cancel, disable, revoke access or accept a newer turn. Check both history and waiting state on the next message. Repeat for duplicate delivery and photo handoff.
- Demonstrate exactly one accepted handoff, no partial state on rejection and no reversal of accepted history after a later reset. Obtain owner and Member C sign-off on #15.

### P2.4-03 · [#46](https://github.com/pointfex-hq/plugent/issues/46) Recover interrupted turns without duplicate work or spend

Start failure fixtures now. Integrate after the acceptance ordering is agreed in #15 and P2.4-02.

The controller enqueues queued replays. CLAIM only admits queued turns. A worker lost after claim leaves running state until expiry. The text and photo TTLs differ.

- Document bounded recovery for enqueue loss, worker loss before and after provider dispatch, network timeout, expired photos and Redis errors. Never repeat an uncertain paid call automatically. Preserve request conflict and session checks.
- Exercise actual Rails, Sidekiq and Redis with a scripted provider. Kill a disposable worker after claim, redeliver, and resume. Prove a bounded terminal result and rejection of late completion, with no duplicate history, provider spend or stale cards.
- Record queue, claim, terminal state, reservation and expiry evidence for duplicate submissions, changed content, another shop and a second owner. Keep photo bytes and credentials out of evidence.

### P2.4-04 · [#47](https://github.com/pointfex-hq/plugent/issues/47) Make polling, cancellation and account switching recoverable

Build against scripted responses in parallel. Verify with P2.4-01 and P2.4-03 before merge.

previewPolling.js stops after 90 intervals of 500 ms and may return a nonterminal turn. TestChat.vue keeps a retry ID. Distinguish an interrupted read from a failed turn.

- Offer resume for pending reads without creating another turn. Handle lost POST responses, failed and expired turns, cancellation and reset. Preserve the original request ID only for the same attempt.
- Use fake timers and late responses to test timeout, retry, double click, account switch, unmount and disabled controls. Old replies, photos and session IDs must never appear in a new shop.
- Walk through desktop and 360 px layouts with two owners and Staff. Verify keyboard access, clear pending and terminal states, handoff and photo behavior.

### P2.4-05 · [#48](https://github.com/pointfex-hq/plugent/issues/48) Restrict preview diagnostics to safe fields

Independent of #15. Coordinate any owner-visible trace changes with P2.4-04.

PreviewTurnJob#sanitize_trace selects event keys including arguments, error and result_summary. A key list alone does not constrain nested values. PreviewTurns#public_data removes specific internal fields.

- Define a bounded diagnostic schema for tool names, counts, timing, status and reason codes. Check existing consumers. Redact before storing diagnostics and before serializing legacy rows. Preserve authorized answer evidence.
- Inject synthetic markers in nested arguments, provider errors, result summaries, captions and private fields. Assert absence in diagnostics, POST replay, GET, logs and Vue trace rendering. Test malformed and oversized events.
- Verify suppression, inactive membership and cross-shop denial. Document diagnostic lifetime and the outstanding retention decision before real data.

### P2.4-06 · [#49](https://github.com/pointfex-hq/plugent/issues/49) Verify the combined Owner Test Chat candidate

After P2.4-01 through 05, integrate with #16–#19 and the Phase 2.3 tree from #43. Start the harness earlier.

Existing scripted request and job specs cover parts of this path. The combined gate needs actual worker delivery, restricted roles and authenticated browser evidence on one revision.

- Seed two fictional shops with mapped CSV, 50 variants, published and private notes, hidden products and similar SKUs. Use separate runtime and migration roles, two owners and Staff. Run real Rails, Sidekiq and Redis with scripted success, timeout, quota and malformed responses.
- Check follow-ups, changed prices, conflicting budgets, unsupported promises, policy conflicts, cancellation, concurrent duplicate requests, switch-shop isolation and kill switch. Reconcile reservations and accepted history. Verify zero live sends.
- Publish reproducible redacted browser, API, worker and rollback evidence with revision, commands and failures. Run Plugent RSpec, Vue and changed-file lint. Recheck after any fix. Keep live and human scores separate.

### P2.4-07 · [#50](https://github.com/pointfex-hq/plugent/issues/50) Reconcile Phase 2 issues and record the release decision

Track now. Close last after P2.4-06 and applicable independent checks. Owner coordinates Member A, B, C and reviewers.

PR #3 merged through #57. #4–10, #16–18, #27–28 and #33–37 are closed. See the [active queue](OPEN_ISSUES.md). The ledger below preserves the initial review tasks.

- Map every open Phase 2 issue to merged commits, tests and missing evidence. Verify PR #3 for unique work, integrate needed changes or record why superseded. Keep #32 and unrelated release branches separate.
- Follow the linked plan for language, photo, target-host load and restore gates. Record actual reviewers, denominators, failures, environment and rollback results. Do not reuse development scores as independent evidence.
- Update STATUS and OPEN_ISSUES, verify the exact dev tree and close each satisfied ticket. Publish Go or No-Go with residual risks and owner decision. Leave unmet checks open. No main promotion or customer activation is implied.

## Merge and closure ledger

| Scope | Evidence on dev | Remaining decision |
| --- | --- | --- |
| #4–#7 | PR #12 integrated database boot, runtime context, provider contract and loop | Match each checklist to migration and dump/load evidence, role isolation, provider failures and loop bounds. Close separately as verified. |
| #8–#10 | PR #13 integrated tools, memory and preview | Check tenant, context and preview evidence against the later implementation. Link the current tests for each ticket. |
| #11 | PR #13 includes the integration suite | Keep the 12 prepared cases distinct from the single live smoke. Record fresh results and human review against the issue criteria. |
| #15–#19 | PRs #20–#23 merged. #24 and #25 closed without merging | Verify seller promise and ambiguous budget regressions on current dev. Compare against existing fixes 8167af1, 1f0f4d7 and 3fc9e19. Record #15 approval, then verify #16, #17, #18 and finally #19. |
| #27–#28, #33–#37 | PRs #29, #30 and #43 merged. Seven closed issues | Retain two-shop fixtures. Tree 98e06c3 passed 237 backend examples with one optional smoke pending and zero failures, plus 24 Vue tests. Repeat on the final candidate. |
| [Photo PR #3](https://github.com/pointfex-hq/plugent/pull/3) | Head 7f18c52 contains four commits without patch equivalents on dev | Evaluate the change from center-v1 to center-white-v3 and empty query vectors before freezing. Test encoder/client compatibility, reindexing, no-match handling and rollback to the old index. Reconcile overlapping docs. |
| #44–#50 | Planned here | Merge reviewed fixes into dev with linked evidence. Close #49 only on an integrated run. Close #50 last after the owner records the decision. |

## Independent acceptance and freeze

1. Pin commit, image digests, encoder and index versions, grants, provider configuration without secrets, fixture versions and rollback target. Use a fresh database and isolated Redis. Verify migrations and schema load separately. Record the first failing case and rerun affected gates after changes.
2. Follow the [conversation gate](PHASE_2_2_AGENTIC_CONVERSATIONS.md). A named fluent reviewer scores full unseen conversations. Report English, Bangla, Banglish and mixed language separately and in aggregate. Require at least 80% scoring 4/5 or above, zero invented critical facts or commitments and zero foreign or private disclosures. Include the [outstanding sample review](OPEN_ISSUES.md#phase-2-freeze) of 25 generated samples plus new two-turn conversations. Keep holdouts separate from regressions.
3. Independently score 120 positive and 120 negative photos. Require at least 102 top-three hits, at most six false accepts and zero foreign, hidden, removed or ineligible results. Record dataset provenance and misses.
4. Follow the [target-host procedure](HOW_TO_RUN.md#phase-2-teammate-checks). Require 100 completed turns across 50 concurrent conversations, no losses, mean first reply under 10 seconds and at least 95 within 30 seconds. Capture queue and worker timings, p50/p95, memory, restarts and reservation totals. Rehearse deletion, backup restore and rollback on an isolated copy before sign-off.
5. Attach a redacted evidence table to #50 with one row per gate listing revision, operator, environment, command or walkthrough, expected and observed counts, artifact link, verdict and follow-up. Record missing inputs as pending. A failed gate keeps its issue open. Confirm the remote dev tree after merging and reconcile the ledger against GitHub.

## Boundaries

Use the [architecture](ARCHITECTURE_OVERVIEW.md#phase-24--reliable-owner-test-chat-and-release-evidence--member-c) and [run guide](HOW_TO_RUN.md). Preserve account-scoped endpoints, outcome names and provider-neutral tool contracts. Agree additive metadata with consumers. No planned schema or grant changes. Keep provider pilot approval, paid usage, real-data retention, production activation and promotion to main separate. Do not close unrelated issues or approve requests on another reviewer's behalf.
