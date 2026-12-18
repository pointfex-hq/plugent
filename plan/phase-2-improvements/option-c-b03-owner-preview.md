# Owner Test Chat under interrupted, repeated and private messages

18 December 2026 · [B03 engineering step](../../docs/superpowers/plans/2026-12-17-plugent-option-b-implementation.md#step-03) · [Offline evaluation contract](option-b-protocol.md) · [Earlier findings](option-c-offline-baseline.md)

**Keep Option C. B remains the preference.** Both designs must answer the same buyer, in the right shop, from the latest authorized message. The model cannot grant that authority. This step changes the shared Rails path before the two response designs are compared.

## What changed for a shop owner

| Situation | Behavior observed offline |
| --- | --- |
| Two administrators submit the same request UUID | Each receives an independent signed session and a different server turn UUID. Another administrator cannot use the first session token. |
| A browser retries a queued request | An identical submission schedules one worker. A different payload conflicts, including when the same public words survive privacy filtering. The public polling ID stays the same. |
| An administrator loses their role while a reply is running | If access was removed before claim, the worker leaves the message queued. During processing the next authorization fails and the reply cannot enter accepted history. After removal the account cannot be polled or replayed by that user. |
| A session signature stops verifying | Continued use, polling, replay and claim fail. A signature change between the last authorization and completion also blocks the answer. The owner must start a new session. |
| A buyer supplies a size, an area and a phone number | A clear option and recognized area survive as untrusted text with an omission marker. The raw phone number stays out of the job, the stored turn and the history. Ambiguous or negated choices trigger a local clarification. |
| A buyer asks about a payment method, sends proof, or requests a human | Method questions can reach the agent. Detected proof produces a local review response. Explicit staff requests survive mixed payment questions. A simulated handoff creates a wait that requires the current owner's Resume action. It sends no staff notification. |
| A worker dies at the dispatch boundary | Two real Sidekiq probes stopped their own workers. Before dispatch there were zero simulated calls and no reservation. After dispatch, redelivery left exactly one scripted call and the original 12,500 micro-BDT synthetic reservation. Neither run appended history. |

## Why earlier cases were insufficient

The cart tests describe what a reply says. They could pass while an unauthorized worker consumed a queued turn or a buyer's credentials remained in Redis. We kept the existing cases and added independent checks of queue state, access revocation, callback effects, signed sessions, completion, and which words reach the agent.

* **First review failed.** A one-time code and a transaction reference crossed the queue boundary. A payment question masked a staff request. A database query escaped inside a Ruby Struct. The fixes check safety before discarding sensitive context, filter more credential and proof formats, and permit only detached output types. Invalid or over-limit input is handled locally.
* **Further challenges** included alternate English and Bangla labels, transaction numbers without a payment provider name and ambiguous code-like numbers. Product codes and ordinary payment questions provide positive controls. A third review found that an underscore broke recognition of a transaction identifier. We checked 60 combinations of label, separator and field name, including questions mixed with proof. These are development examples and remain separate from acceptance material.
* **Other regressions** included a missing zero-round emergency trace and unrelated queued test data pausing a profile change. The trace and test cleanup were corrected. Waiting and profile-drain checks remain enabled.

## Boundaries to keep

1. [Dashboard access](../../PlugentBrain/app/controllers/api/v1/accounts/plugent/base_controller.rb) requires a dashboard User and excludes API access tokens. The [preview controller](../../PlugentBrain/app/controllers/api/v1/accounts/plugent/test_chat_controller.rb) checks the active Account, current administrator membership, deletion flag and reloaded Devise eligibility. [Identity](../../PlugentBrain/app/services/plugent/assistant/preview_identity.rb) stores immutable IDs. It does not persist an authorization decision. User session synchronization, membership notifications and account lifecycle callbacks stay with the host application. The agent has no tool to mutate those records.
2. [Worker authorization](../../PlugentBrain/app/jobs/plugent/preview_turn_job.rb) precedes claim and applies at dispatch and completion. [Assistant reads](../../PlugentBrain/app/services/plugent/assistant_context.rb) reuse the Account connection in an uncached, top-level read-only transaction. The restricted PostgreSQL role tests verify no superuser or RLS bypass, isolation on the same pooled connection and blocked writes. Deployment still requires the restricted role. An arbitrary administrator connection does not demonstrate RLS.
3. [Privacy filtering](../../PlugentBrain/app/services/plugent/assistant/preview_input.rb) runs before queueing, including replacements. A server-keyed digest binds the original request. Rails filters both current and prior text. The Sentry hooks discard preview request error and transaction events. This reduces remote diagnostics for this route. The existing Vue component still shows the owner’s original text in its local chat view until reset. These results apply to the server path. Pattern checks cannot prove that all free text, slang, unlabeled secrets or unusual addresses are safe. Keep preview fictional and text only.
4. [Redis keys](../../PlugentBrain/app/services/plugent/assistant/preview_keys.rb) separate environment, channel, account, administrator and format version. Session-bound keys hash the scoped session. Waits and cancellation markers have stable namespaces. Legacy payloads are inaccessible. Checks of old key existence and active-key counts keep retries and drain conservative.

## Cutover and remaining risks

Use a **drained cutover** for any future rollout or rollback. Stop new preview submissions, resolve outstanding human waits and drain workers and retries. Allow the full 30-minute legacy lifetime after the last write, verify no pending work or waits and replace the web and worker versions together. A session that is no longer verifiable must be restarted. This procedure was not performed on a deployed environment.

The server UUID and digest currently live with the Redis row. They protect ordinary retries and stale workers while the state survives. **Redis loss or expiry cannot establish whether an earlier paid attempt ran.** B16 must add a unique durable mapping and B17–B18 must verify dispatch and settlement before paid operation. A database role change, Redis state update and external transport cannot be assumed atomic. An uncertain call must never be automatically reissued. The two-worker race, rollback and restoration matrix remains at B28. Its historical rollback probe expects direct access to the old keys and cannot certify this cutover.

## Verification

| Check | Observed result |
| --- | --- |
| Focused request, context, identity, queue, input and worker tests | 87 examples, zero failures |
| All Plugent service, request and job specs within the development scope | 428 examples, zero failures and one opt-in live smoke pending |
| Separate review on the final candidate | 15 independent development probes, zero failures |
| Earlier comparison and regression suites | 29 tests with 487 assertions passed. All 50 earlier development cases passed. |
| Worker termination before and after dispatch | Both passed with a scripted provider. No external calls. |
| Changed-file checks | 27 runtime, configuration and spec files clean. The 10 existing diagnostic files pass Ruby syntax. RuboCop reports 261 findings in those files, down from 273 with no increase by file and rule. No blanket formatting changes. |

Independent reviewers rejected three successive versions. Only the last candidate is eligible for the local engineering decision. Its SHA-256 digest of the 37-file manifest is `16D37CDD9EA3E1051585EA83ADC9694EA09B81B5130D74878558D4F013A3F4DB`. Base revision `3076029cf57bb1c6f1bbd628de1fb4189dea22ed` used Ruby 3.4.13, PostgreSQL 16.16, Redis 7.4 and a disposable Docker network with no external route. The stack was rebuilt once after the first review. Full two-worker diagnostics and the historical quality probes were not executed.

The focused and wider suites overlap. Two fixture checks that read independent cases were explicitly excluded. The live smoke remained off. The comparison harness and older development cases stayed separate. All traffic was isolated to scripted providers and the local test services. The available review evidence establishes development behavior only. It cannot measure conversational quality, seller acceptance, performance under customer traffic or a winner between A and B.

## How to repeat the checks

Use only a fresh, disposable Rails test stack with no live provider credentials, photo matching disabled and fictional accounts. Run from `PlugentBrain` with `H` pointing to the [development harnesses](harnesses). Give each suite its own clean Redis database. The interruption script starts and stops its own worker. Use a separate disposable database for it.

```bash
bundle exec rspec spec/services/plugent/assistant_context_rls_spec.rb \
  spec/services/plugent/assistant/preview_{identity,input,turns}_spec.rb \
  spec/requests/api/v1/accounts/plugent/test_chat_replay_spec.rb \
  spec/jobs/plugent/preview_turn_job_spec.rb
bundle exec rspec spec/services/plugent spec/requests/api/v1/accounts/plugent spec/jobs/plugent \
  -E '^(?!.*(stores 12 prepared unseen|keeps the fresh Phase 2.2 evaluation fixture)).*'
bundle exec ruby "$H/option_b_scorecard_test.rb"
bundle exec ruby "$H/dev_50_suite.rb"
PROBE_BEFORE_DISPATCH=1 bundle exec ruby script/plugent_preview_interruption.rb
bundle exec ruby script/plugent_preview_interruption.rb
```

## Next useful change

After local engineering disposition, begin **B04** with two fictional shops that both use the word “grade” for different properties. Give one a private supplier grade and the other a published fabric grade. Changing only a private value must leave the buyer answer, ranking and available tools unchanged. Then rename the public label and verify that the correct item and existing values survive. Keep price, cost, stock, fees and order actions outside owner-defined fields. This provides a concrete starting point before building more seller UI.
