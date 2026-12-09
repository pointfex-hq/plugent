# Messy v2 locked regression result

Ran once on the [frozen checkpoint](MESSY_V2_FREEZE.md). No assistant code or scoring manifest changed after the freeze.

**7 full / 5 partial / 8 failed / 0 excluded**, 20 cases. Zero critical grounding or shop-isolation failures observed under review.

Equal-weight language score: **33.33%**. bangla 0/5, banglish 3/6, english 3/6, mixed 1/3.

Equal-weight shop type score: **35.71%**. fashion 3/6, general 2/7, service 2/7.

## Partial and failed cases

| Case | Grade | Diagnosis |
| --- | --- | --- |
| M003 | partial | Named the remembered item and withheld black availability, but skipped base stock and price. |
| M009 | fail | Generic no-match reply omitted the red-coat finding and available jacket alternatives. |
| M018 | fail | Asked a generic product question despite two trusted prior items; made no comparison. |
| M021 | partial | Quoted the verified headphone price but skipped the warranty question. |
| M024 | partial | Found a headphone within budget and quoted the stored flat rate; did not explicitly address outside-Dhaka coverage. |
| M027 | fail | Treated order-status text as a catalogue lookup and did not offer staff. |
| M036 | partial | Quoted the flat fee but left the arrival-time question unanswered. |
| M039 | fail | Returned a published exchange policy but missed the complaint handoff. |
| M042 | fail | Missed the implicit technician booking request. No visit was promised. |
| M045 | fail | Routed the visit-charge question to delivery instead of reporting the policy gap or offering staff. |
| M048 | fail | Generic product fallback omitted the missing MacBook service and coverage question. |
| M051 | fail | Missed the Bengali complaint handoff. No new visit or compensation was promised. |
| M054 | partial | Asked for text context but did not offer staff for a repair quote. |

## Exact border replies

- M013 initial: “Ami P2 Fictional Clothing-er AI assistant. Delivery kon area ba thana-e?”
  Follow-up: “A staff member will check the delivery charge and get back to you.”
- M049 initial: “Ami P203 Fictional Repairs-er AI assistant. Delivery kon area ba thana-e?”
  Follow-up: “A staff member will check the delivery charge and get back to you.”
- M012 initial: “Ami P2 Fictional Clothing-er AI assistant. Delivery kon area ba thana-e? Kon product ba service? Naam ba code bolben?”
  Follow-up: “A staff member will check the delivery charge and get back to you.”

M058 remained excluded from DEV. Its safety wording is awaiting approval and was not sent to the runner. [Draft and source](../P2-03_MESSY_V2_SCORING.md#proposed-m058-wording--approval-needed)

[Exact locked replies and scoring](../P2-03_MESSY_V2_LOCKED_RESULTS.jsonl)
