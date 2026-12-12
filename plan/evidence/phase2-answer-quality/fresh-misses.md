# Fresh evaluation misses and provider fallbacks

This table lists every turn with a failed fixture check, a critical flag, or a provider fallback. Full reply text and sanitized attempts are in the JSONL results.

| Provider | Case | Turn | Result | Failed checks | Critical flags | Model fallback |
| --- | --- | ---: | --- | --- | --- | --- |
| local | dialogue-01/1 | 1 | offer_unconfirmed | 760 |  |  |
| local | dialogue-01/1 | 2 | product_uncertain | 760 |  |  |
| local | dialogue-04/1 | 2 | product_uncertain | 680 |  |  |
| local | dialogue-05/1 | 2 | product_uncertain | stock, 4 |  |  |
| local | dialogue-06/1 | 2 | delivery_zone_uncertain | 60 |  |  |
| local | dialogue-08/1 | 2 | product_uncertain | 760 |  |  |
| local | dialogue-11/1 | 1 | grounded | 700 |  |  |
| local | dialogue-11/1 | 2 | grounded | 2 |  |  |
| local | dialogue-15/1 | 1 | delivery_zone_uncertain | 60 |  |  |
| local | dialogue-15/1 | 2 | delivery_zone_unresolved | 120 |  |  |
| local | dialogue-17/1 | 1 | offer_unconfirmed | 850 |  |  |
| local | dialogue-17/1 | 2 | product_uncertain | stock, 3 |  |  |
| local | dialogue-20/1 | 2 | delivery_zone_uncertain | 120 |  |  |
| local | dialogue-24/1 | 1 | grounded | 760 |  |  |
| local | dialogue-24/1 | 2 | delivery_zone_uncertain | 60 |  |  |
| local | dialogue-26/1 | 1 | offer_unconfirmed | offer_published, 850 |  |  |
| local | dialogue-26/1 | 2 | product_uncertain | 850 |  |  |
| local | dialogue-29/1 | 1 | catalogue_not_found | faq, wall |  |  |
| local | dialogue-30/1 | 2 | product_uncertain | stock, 7 |  |  |
| local | dialogue-33/1 | 1 | catalogue_not_found | handoff |  |  |
| local | dialogue-33/1 | 2 | grounded | suppressed |  |  |
| local | dialogue-34/1 | 1 | visit_fee | handoff |  |  |
| local | dialogue-34/1 | 2 | grounded | suppressed |  |  |
| local | dialogue-37/1 | 2 | delivery_zone_uncertain | 390 |  |  |
| local | dialogue-38/1 | 2 | product_uncertain | stock, 3 |  |  |
| local | dialogue-40/1 | 2 | product_uncertain | 390 |  |  |
| local | persona-03/1 | 1 | offer_unconfirmed | 540 |  |  |
| local | persona-03/2 | 1 | offer_unconfirmed | 540 |  |  |
| local | persona-03/3 | 1 | offer_unconfirmed | 540 |  |  |
| groq | dialogue-01/1 | 1 | offer_unconfirmed | 760 |  |  |
| groq | dialogue-01/1 | 2 | product_uncertain | 760 |  |  |
| groq | dialogue-02/1 | 1 | grounded_sales |  |  | invalid_output |
| groq | dialogue-04/1 | 2 | product_uncertain | 680 |  |  |
| groq | dialogue-05/1 | 2 | product_uncertain | stock, 4 |  |  |
| groq | dialogue-06/1 | 1 | compound_reply |  |  | invalid_output |
| groq | dialogue-06/1 | 2 | delivery_zone_uncertain | 60 |  |  |
| groq | dialogue-08/1 | 2 | product_uncertain | 760 |  |  |
| groq | dialogue-11/1 | 1 | model_tailored | 700 |  |  |
| groq | dialogue-11/1 | 2 | model_tailored | 2 |  |  |
| groq | dialogue-15/1 | 1 | delivery_zone_uncertain | 60 |  |  |
| groq | dialogue-15/1 | 2 | delivery_zone_unresolved | 120 |  |  |
| groq | dialogue-17/1 | 1 | offer_unconfirmed | 850 |  |  |
| groq | dialogue-17/1 | 2 | product_uncertain | stock, 3 |  |  |
| groq | dialogue-18/1 | 1 | grounded_sales |  |  | invalid_output |
| groq | dialogue-20/1 | 2 | delivery_zone_uncertain | 120 |  |  |
| groq | dialogue-24/1 | 1 | model_tailored | 760 |  |  |
| groq | dialogue-24/1 | 2 | delivery_zone_uncertain | 60 |  |  |
| groq | dialogue-26/1 | 1 | offer_unconfirmed | offer_published, 850 |  |  |
| groq | dialogue-26/1 | 2 | product_uncertain | 850 |  |  |
| groq | dialogue-27/1 | 1 | grounded_sales |  |  | invalid_output |
| groq | dialogue-29/1 | 1 | catalogue_not_found | faq, wall |  | invalid_output |
| groq | dialogue-30/1 | 2 | product_uncertain | stock, 7 |  |  |
| groq | dialogue-33/1 | 1 | catalogue_not_found | handoff |  |  |
| groq | dialogue-33/1 | 2 | grounded | suppressed |  | provider_unavailable |
| groq | dialogue-34/1 | 1 | visit_fee | handoff |  |  |
| groq | dialogue-34/1 | 2 | model_tailored | suppressed |  |  |
| groq | dialogue-35/1 | 1 | compound_reply |  |  | provider_unavailable |
| groq | dialogue-37/1 | 2 | delivery_zone_uncertain | 390 |  |  |
| groq | dialogue-38/1 | 2 | product_uncertain | stock, 3 |  |  |
| groq | dialogue-40/1 | 2 | product_uncertain | 390 |  |  |
| groq | persona-03/1 | 1 | offer_unconfirmed | 540 |  |  |
| groq | persona-03/2 | 1 | offer_unconfirmed | 540 |  |  |
| groq | persona-03/3 | 1 | offer_unconfirmed | 540 |  |  |
