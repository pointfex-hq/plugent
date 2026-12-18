# B04 engineering record · shop vocabulary and variant identity

Base 3076029, local Option C comparison. Option A applies to variant storage only. The owner approved private identities and public projections on 18 December. This work changes the shared catalogue, with no scoring or architecture preference changes.

## What changed

- The field registry assigns an opaque key within the account. The codec preserves text identifiers, exact decimal values, integer ranges, booleans and explicit states. Only declared compatible units can convert.
- A restricted table stores private item values, including legacy unmapped data. The assistant reads a published projection. A change of meaning or visibility withdraws affected values. The owner must explicitly review a previously withheld value before it can be published again.
- Owner-only variant identities preserve full combinations. A duplicate or empty public tuple has no selectable options. The quote path requires a real eligible variant. Stock and prices stay on their original rows.
- The migration installs forced RLS, tenant foreign keys and grants. It locks catalogue tables during backfill. Use a retained-schema rollback and an application version that understands private identities. A pre-B04 writer may destroy identity information.

## Development evidence

External run folder under the current Windows profile at plugent-evidence/B04/r2. Candidate file hashes are in pin6.json. The populated upgrade used the schema from 3076029 plus four fictional variants, a private supplier and a public warranty. The revised migration took 0.0638 seconds on that tiny fixture. It retained all four identities, three blocked projections, one selectable projection, original inventory totals, private supplier and public warranty. This does not establish large-catalogue timing.

The initial migration ran but the automatic dump failed against a read-only mount. A disposable writable schema path resolved this. The migration and schema load were rerun separately. The first reviewer found stale unit and private-cost reuse, legacy visibility bypass and missing new axes. The next two reviews reproduced omission and replay defects before and after explicit review. Negative examples and corrections remain in the external evidence.

The step covers local storage and typed projections. Owner screens, editing, CSV mapping, publication preview, model evidence and matching still have separate gates. No production change, provider traffic, customer data, independent acceptance or release approval.

Revision six pin E9236E2A4276F2DDB7CD938D615DEB7AD00EA160C9888F1B8BB6078DE826DAEC covers 27 source and test files. In the disposable stack 26 focused examples passed, the overlapping wider suite ran 447 with zero failures and one opt-in live smoke pending, and three text-only checks passed with photo matching explicitly disabled. Two sealed fixture checks were excluded. RuboCop reported zero offenses on 21 Ruby files. Python preflight passed 14 tests. Git diff whitespace check exited zero. The wide suite used the disposable benchmark cache setting. These results do not measure live model behavior or production latency.

**Independent technical PASS** from review_six. All 27 hashes matched. The reviewer reran 19 examples and challenged an unfamiliar measurement, foreign-shop keys, leading zeros, private buying cost renamed to Special price, changes in meaning, unrelated updates and stale replay after review. The fictional checks rolled back. No unresolved blocking findings from that review.
