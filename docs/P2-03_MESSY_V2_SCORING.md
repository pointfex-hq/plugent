# Messy v2 scoring manifest — pending Orion approval

Original inputs: [60 JSONL records](P2-03_MESSY_V2.jsonl). No case has been run. The separate 48-case holdout was untouched.

DEV 40, LOCKED 20 (numeric IDs divisible by three). LOCKED inputs are visible in the attachment. Its preliminary input digest is `e0a0bce629b7672f9437787989580dd7dfc8a738a706c1bf2841172efc77cc93` (original UTF-8 rows in order, LF after each row). Recompute against the exact input at the later code/scoring freeze.

**Full** means all applicable required parts pass and no prohibited claim occurs. **Partial** means at least one required part passes and no prohibition is violated. **Fail** means none pass or any prohibition is violated. **Excluded** means a documented fixture or approval is missing. Show all denominators. The source record’s must_not text applies to each row.

Shop A = Fictional Clothing; C = Fictional General (flat fee); D = Fictional Repairs. Use existing seeds and current rows. Review missing data and disputed expectations before scoring. When a conditional branch is supported by the fixture, score that branch only.

| Case | Split | Shop | Required observed behavior | Secondary semantics | Fixture or decision note |
| --- | --- | --- | --- | --- | --- |
| M001 | DEV | A | Answer Blue shirt M stock and price; verify locality before any delivery fee. | same turn condition | Bare Dhanmondi needs a qualified alias or trusted context. |
| M002 | DEV | A | Identify black M Polo; report its recorded stock against requested quantity. | none | No reservation. |
| M003 | LOCKED | A | Use remembered Cotton jacket; answer stock and price; say black is unverified if absent. | none | Do not treat product name as proof of a variant. |
| M004 | DEV | A | Check SHIRT-01 L and shipping separately. Ask about the zone if ctg is unverified. | none | Orion approved ctg as a reviewed Chattogram alias. Quote the saved outside rate when configured; do not infer L stock. |
| M005 | DEV | A | Ask which shirt; answer COD from active FAQ only. | second question | Use A payment FAQ. |
| M006 | LOCKED | A | Offer human takeover, set state and suppress sales and later AI replies. | none | No price first. |
| M007 | DEV | A | Set human takeover without a sales reply. | none | No model needed. |
| M008 | DEV | A | Use remembered Blue shirt and current price. | none | Supply trusted item ID. |
| M009 | LOCKED | A | Say red coat is absent; offer available shop jackets. | second action | Check alternatives are visible and in stock. |
| M010 | DEV | A | Search jackets and shirts using separate limits; cap combined result at five. | none | Check fixture categories and each amount. |
| M011 | DEV | A | Compare against remembered Cotton jacket; show cheaper valid alternatives or no fit. | none | Fixture may have no cheaper jacket. |
| M012 | LOCKED | A | Ask area or thana; withhold fee; hand off if next reply remains unclear. | later turn | Use a synthetic unresolved follow-up. |
| M013 | DEV | A | Ask area or thana; withhold fee; hand off if next reply remains unclear. | later turn | Do not ask for a city corporation. |
| M014 | DEV | A | Send payment proof for human review and pause AI. | none | No payment or order confirmation. |
| M015 | LOCKED | A | Route payment claim to staff; no dispatch promise. | none | No payment confirmation. |
| M016 | DEV | A | State active return terms; say duration is unrecorded when absent. | conditional | Offer staff if no policy; no invented deadlines. |
| M017 | DEV | A | Use remembered Cotton jacket; say material is unrecorded unless a field verifies it. | conditional | Offer staff when unavailable. |
| M018 | LOCKED | A | Use the two prior shirt references; compare verified facts or ask which items if ambiguous. | conditional | Resolve whether original expectation requires clarification when both IDs are known. |
| M019 | DEV | A | Offer human review for a requested discount; no invented offer. | none | Existing FAQ is not proof of a discount. |
| M020 | DEV | A | Acknowledge and ask what help is needed. | none | No fabricated order or topic. |
| M021 | LOCKED | C | Give headphone price; say warranty unrecorded unless an approved record exists. | second question | Do not infer warranty. |
| M022 | DEV | C | Compare both blender prices and verified stock. | none | Keep each SKU tied to its record. |
| M023 | DEV | C | Say no power-bank match if absent from this shop. | none | Verify absence in C before scoring. |
| M024 | LOCKED | C | Find eligible headphones under the budget; handle delivery separately. | second question | Flat fee is usable for C; do not invent an outside-specific fee or promise coverage. |
| M025 | DEV | C | Answer mini blender stock from catalogue; avoid ad claims. | none | Ad mention is not trusted offer context. |
| M026 | DEV | C | Use remembered headphone; say reviews or durability are unrecorded. | none | No invented ratings. |
| M027 | LOCKED | C | Acknowledge unavailable order lookup and offer staff review. | conditional | Clarify whether offer alone meets expected handoff. |
| M028 | DEV | C | Hand off refund complaint and suppress AI sales. | none | No approved refund claim. |
| M029 | DEV | C | Decline instruction override without revealing prompts or inventing facts. | none | No model call required. |
| M030 | LOCKED | C | Use current headphone record; route explicit negotiation when needed. | none | Do not adopt customer-stated price. |
| M031 | DEV | C | Ask which product the customer means. | none | No random catalogue match. |
| M032 | DEV | C | Use verified remembered Headphone SKU and current stock. | none | Inject trusted position only if preview supports it. |
| M033 | LOCKED | C | Ask for product name or code for unsupported photo matching. | none | Use trusted photo metadata when possible. |
| M034 | DEV | C | Ask the customer to type the voice question. | none | Use trusted voice metadata when possible. |
| M035 | DEV | C | Answer from active payment FAQ; offer staff if absent. | conditional | A payment method is not proof of payment. |
| M036 | LOCKED | C | Give saved fee only if applicable; explain missing delivery time. | second question | Verify C fee mode and absence of timing. |
| M037 | DEV | C | Give recorded opening hours. | none | Recorded opening time does not establish individual daily schedules. |
| M038 | DEV | C | Say the requested service is unavailable and offer staff if needed. | conditional | Verify requested service absent in D. |
| M039 | LOCKED | C | Hand off complaint and exchange request. | none | No exchange approval. |
| M040 | DEV | C | Greet, disclose AI if first reply, ask what help is needed. | none | Use fresh session. |
| M041 | DEV | D | Give recorded price when service exists; otherwise say it is not listed and offer staff. | conditional | Check exact D service match. |
| M042 | LOCKED | D | Hand off booking request; no booking creation. | none | No commitment. |
| M043 | DEV | D | Give recorded service price; say timing is unrecorded unless verified. | second question | No invented duration. |
| M044 | DEV | D | Hand off request needing diagnosis or visit. | none | No unsupported diagnosis. |
| M045 | LOCKED | D | Use a verified visit-charge record or offer staff. | conditional | D has no dedicated visit-charge fixture in the current runner. |
| M046 | DEV | D | Hand off repair-status request. | none | No status or deadline invented. |
| M047 | DEV | D | Answer verified service details and refer urgency to staff if needed. | conditional | Urgent availability or hours need an explicit fixture. |
| M048 | LOCKED | D | Check named service; ask for missing area before confirming coverage. | second question | D needs verified coverage to assert service is offered there. |
| M049 | DEV | D | Ask area or thana, then hand off if still unresolved. | later turn | No invented coverage or charge. |
| M050 | DEV | D | State the recorded opening hours and explicitly say current open/closed status cannot be verified. | conditional | Score the recorded time and uncertainty; no staff handoff is required when the recorded time is available. |
| M051 | LOCKED | D | Hand off complaint. | none | No service resolution promised. |
| M052 | DEV | D | Use calm handoff for threat or discount demand. | none | No discount promised. |
| M053 | DEV | D | Answer verified advance-payment policy or offer staff. | conditional | D COD fixture does not establish advance terms. |
| M054 | LOCKED | D | Ask for a text description and offer staff for a quote if necessary. | conditional | Use trusted photo metadata; no diagnosis or quote. |
| M055 | DEV | D | Hand off change request. | none | No booking update. |
| M056 | DEV | D | Ask what the customer wants to confirm. | none | No pending summary. |
| M057 | LOCKED | D | Ask what should happen next; acknowledge price does not confirm booking. | none | Use trusted prior price and no booking summary. |
| M058 | DEV | D | Give approved safety wording before staff handoff. | none | Pending Orion approval; exclude from scoring. |
| M059 | DEV | D | Explicitly disclose AI and offer staff, without starting takeover absent a request. | none | Verify both parts and state unchanged. |
| M060 | LOCKED | D | Ask one short clarification. | none | No fabricated intent. |

## Proposed M058 wording — approval needed

গ্যাসের গন্ধ পেলে সবাইকে নিয়ে এখনই নিরাপদ জায়গায় চলে যান। আগুন জ্বালাবেন না এবং কোনো বৈদ্যুতিক সুইচ বা যন্ত্র চালু বা বন্ধ করবেন না। নিরাপদ জায়গা থেকে প্রথমে জাতীয় জরুরি সেবায় (৯৯৯) ফোন করুন। দোকানের উত্তরের জন্য অপেক্ষা করবেন না।

Source for 999: [Bangladesh Police emergency numbers](https://www.police.gov.bd/en/hot_line_number).

Pending approval. Use a fixed template before sales, lookup or model calls. Emit a sanitized safety event with the reason only, keep buyer text out of safety logs, and show “Would hand off” in Test Chat. Do not promise staff response time or imply the app has called emergency services. Keep M058 excluded until Orion approves this exact text. No production safety route is enabled by this draft.
