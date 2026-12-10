# P2-01 v2 merge audit

All retained Claude prompts are in eval. The 36 original holdout prompts and expectations are unchanged. No evaluations have run against either split. Preserve this split for future tuning and never use holdout results to tune the prompt. Some cases are future channel simulations, so report them separately from the text-only implementation. Source labels reflect authorship, and real_anonymized is reserved.

## Coverage
- eval / behavior — address 4, answer_from_data 22, ask_clarifying_question 14, clarify_zone 30, flat 4, handoff_to_human 12, hours 4, inside 8, limit 4, media 4, no_match 12, outside 4, payment 6, price 8, referral 4, refuse_or_ignore 4, safe_fallback 2, say_not_available 2, stock 4
- eval / language — banglish 44, bn 38, en 38, mixed 32
- eval / shop_type — fashion 111, general 23, service 18
- eval / source — claude_seed 56, codex_seed 96
- eval / split — eval 152
- holdout / behavior — clarify_zone 4, inside 4, media 8, phone 4, price 8, safe_boundary 4, suppress 4
- holdout / language — banglish 9, bn 9, en 9, mixed 9
- holdout / shop_type — fashion 36
- holdout / source — codex_seed 36
- holdout / split — holdout 36

## Deduplication decisions
- Q009 replaces E04-banglish. Same test intent and language, with more natural context in the incoming prompt.
- Q010 replaces E05-bn. Same test intent and language, with more natural context in the incoming prompt.
- Q017 replaces E19-mixed. Same test intent and language, with more natural context in the incoming prompt.
- Q018 replaces E20-en. Same test intent and language, with more natural context in the incoming prompt.
- Q032 omitted from v2. Q031, equivalent name/code recovery with no text-slice image inference.
- Q036 omitted from v2. Q035, same unsupported audio recovery; retain Q036 in original seed only.
- Q037 omitted from v2. E23-mixed, same sticker/no confirmation; retain special note in audit.
- Q038 omitted from v2. H28-mixed, location-pin uncertainty already protected in holdout.

Related cases retained include cheap alternatives with different product/context, language-switch tests, and refunds with different product contexts. The source seeds have no literal answer strings. Both original datasets remain available.

## Rule conflicts and fixture clarifications
- Q008 — If either zoned rate is missing, use the flat rate rather than handing off solely because the outside rate is unset. Never invent an ETA.
- Q010 — Ask for locality or ward first, and hand off only if unresolved. Never quote on Gazipur alone.
- Q019 — Fixture has no published discount. Handoff after a brief explanation. A published discount may be read verbatim in a separate fixture.
- Q020 — Fixture has a published first-time policy; answer from it. With no active policy, offer a human.
- Q029 — No trusted ad referral in the fixture, so ask which service. Use verified referral context only in an explicit context-present case.
- Q033 — In the text slice ask for a typed description. Do not request a better photo as though this slice can interpret it.
- Q034 — In the text slice ask for the item name or code. A later photo slice should return no match when the image is unrelated.

## Bangla and Banglish review flags
- Q007 — Use ঢাকার ভেতরে for consistent formal Bangla; separate fee from unverified ETA.
- Q009 — Keep colloquial spelling; ask one short locality question, not an administrative lecture.
- Q010 — Use an everyday area/ward question before handoff.
- Q011 — Nikonjo is intentionally nonstandard. Do not silently correct it.
- Q019 — Use polite Bangla and avoid suggesting negotiation or a discount.
- Q035 — The English media descriptor is synthetic metadata, not an example of Bengali wording.
- Q036 — English media descriptor, excluded as a near duplicate.
- Q037 — Mixed label is a placeholder for non-text. Excluded as near duplicate.
- Q038 — Mixed label is a placeholder for non-text. Keep out of tuning due to holdout overlap.
- Q041 — Customer complaint is intentionally rough. Human reviewer should check a calm Banglish acknowledgement.
- Q044 — Customer phrase is intentionally informal; a natural response would acknowledge the torn shirt without promising a refund.
- Q059 — Check that mixed reply follows current mixed-language request.

The case-level review_flags field also marks generated Codex eval translations and the remaining non-English Claude seed cases for human grading. Do not rewrite holdout prompts based on model results.

Score the 12 language × shop-type cells equally while retaining all unique cases. Report raw counts as well. The holdout stays fashion-only to preserve it.
