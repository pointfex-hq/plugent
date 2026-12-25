# Pass 5 offline verification

Completed 25 December 2026, Bangladesh time. No inference requests, paid or free. Frozen engine hashes cover 113 assistant Ruby files. Compared with Pass 4, only AgenticTurn, Orchestrator, TurnTrace, BudgetGuard and BusinessTools differ. No new preset or few-shot dialogue.

| Scope | Examples | Passed | Failed | Pending |
|---|---:|---:|---:|---:|
| Controllers | 2387 | 2339 | 0 | 48 |
| Services | 2862 | 2834 | 0 | 28 |
| Jobs, models, requests | 2071 | 1999 | 0 | 72 |
| Remaining Rails groups | 1924 | 1924 | 0 | 0 |
| All Rails | 9244 | 9096 | 0 | 148 |
| Frontend | 5651 | 5651 | 0 | 0 |
| Provider slot and scorecard | 6 | 6 | 0 | 0 |

All 792 Rails spec files were partitioned once across four fresh databases using schema load and the default mock behavior with external networking disabled. Pending examples include missing encryption/MFA configuration and an opt-in live smoke test. The frontend ran 596 test files against a disposable writable copy. Local run logs are in .b09-check/pass5/c0.log through c3.log and ui.log. A Plugent-only run recorded 705 examples with one opt-in smoke test pending. Counts overlap the full suite.

Earlier runs encountered stale Current.account state after AccountBuilder, a contacts sort assertion, populated installation defaults that conflicted with test fixtures, and disabled hosted-service paths expected by mocks. AccountBuilder now clears Current after each test. No contacts, model or mail assertions changed. The clean run did not reproduce the contacts failure. The first frontend invocation reported read-only snapshot errors. The successful rerun used a writable copy without updating repository snapshots.

A separate WebMock check exercised HTTP 503 then HTTP 200 through the real compatible adapter and router with a fake billing guard. Two dispatches, two reserve calls, one model round, unknown failed usage. Orchestrator specs check unique durable attempt numbers, settlement calls, claim expiry, denied budget, long Retry-After, retry cap and Verified behavior. Existing ledger tests exercise unknown debits. No provider charge was measured.

Offline captures matched all 15 archived Pass 4 first-request byte lengths. Replacing only system content and definitions in the same request yielded 33,082 → 31,762 local o200k_base tokens and 152,517 → 146,607 bytes. Gemini token counts remain unknown. Offline fixture checks verified all 18 target questions and 4 prior exchanges, product and variant visibility, absence of private probes and separation of criteria. These checks do not measure conversational quality.
