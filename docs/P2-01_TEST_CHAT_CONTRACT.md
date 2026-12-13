# P2-01 Test Chat contract

> Preview API reference. Check the integrated implementation and recovery rules before changes. [Current status and evidence](team/STATUS.md#start-here)

## Current Owner Test Chat text contract

The Phase 2.1 text path uses the bounded agent loop. With #16, Rails validates the terminal plan and serializes the existing `outcome`, `reply_text`, `reason_code`, `language`, `sources` and owner trace. Grounded sources include only the records used in the displayed facts. Source objects carry `kind`, `id`, `revision`, `label` and `fields_used`. Current text tool kinds are `catalogue_item`, `variant`, `business_setting` and `faq`. A variant price can cite its parent for the label or an inherited price, and variant evidence checks parent `catalogue_item_id` and shop `account_id` ownership. Direct, clarification (`clarify_item`, `clarify_variant`, `clarify_location`, `clarify_preference`, `clarify_budget`), and unavailable replies have empty shop sources. `Agent::DirectReplyBoundary` enforces the seller-evidence boundary on both `DIRECT:` and JSON `mode: "direct"` replies so model prose cannot independently state prices, fees, discounts, availability/sizing, policies, fulfillment timelines, or commitments. The safety-reference path retains its own source shape. Tool evidence handles stay inside the model loop.

POST, GET and DELETE of preview turns and GET of usage keep their existing account scope and payloads. A completed answer reflects the data read and revalidated in that turn.

With #17, `AgentRuntime` revalidates all cited mutable records (`catalogue_item`, `variant`, `business_setting`, `faq` including `published_for_reply` expiry) via `Agent::EvidenceRechecker` before accepting an answer; mid-turn edits or expirations return `safe_fallback` with `reason_code: "stale_evidence"`, empty `sources`, and no memory write. `AgentRuntime` reads a versioned `ConversationMemory` snapshot (30-minute TTL, bounded 12 messages + bounded typed `SessionContext` with zero stored prices/fees) and returns an internal `memory_proposal` without writing when invoked by `PreviewTurnJob`. After rechecking `PreviewPolicy`, `PreviewTurnJob` passes the resolved integer `policy_revision` and commits turn completion, accepted history, and typed context in one atomic Redis Lua script (`PreviewTurns#complete_with_memory`). Cancelled, suppressed, failed, duplicate, and stale concurrent completions (`reason_code: "stale_context"`) leave accepted history and selection untouched. Revision-aware reads exclude legacy untagged history and earlier-policy entries while preserving revision-less callers before transition; on the first revision-tagged commit or any policy-revision change, the Lua script atomically deletes the prior history list before appending so legacy or earlier-policy messages are never restored. [Current architecture](team/ARCHITECTURE_OVERVIEW.md#phase-22-implemented-architecture-1619)

## Historical Phase 2 text slice

Review checkpoint · 9 December 2026 · Phase 2 text slice

Status: review requested. P2-02 is pending APPROVED P2-01. Independent Gate 1 is deferred.

## Inputs and authority

Proposed Owner-only API: POST /api/v1/accounts/:account_id/plugent/test_chat/turns and GET on the resulting turn ID. Use the existing native session, verified Owner membership, and Account-derived transaction scope. A client supplies a UUID request_id, optional opaque preview_session_id issued by the server, and text (UTF-8, 1–2,000 characters after trimming). IDs are scoped to shop and Owner. An optional synthetic event fixture is a server-side test harness input only. Shoppers, integrations, and Staff cannot use the API. Reject attachments and unknown fields at the API boundary. Same Owner/session/request_id and identical content replay the existing turn; changed input produces 409. Pins, media and Meta referrals are mock cases in the evaluation harness for later work.

Rails retrieves allowed sources before generation. Exact SKU goes first, then normalized lexical lookup and bounded recent item references. Use current saved settings and active FAQs. Rails renders every number, policy and stock claim from authorized facts. A turn calls Gemini zero or one time with minimal thinking; no automatic provider retry or model tool loop for this slice. The preview sink cannot send messages or create orders.

## Outputs and errors

- POST returns HTTP 202 with data containing preview_session_id, turn_id, request_id and status (queued). GET returns data with those IDs and status queued, running, completed or failed. Authorize on every read. Discard late results for an old shop or preview session.
- Completed data adds outcome (answer, clarify, no_match, would_handoff, safe_fallback, suppressed), reply_text (string, or null only for suppression), language (bn, banglish, en, mixed), reason_code and sources (array). Example: outcome clarify, reason_code delivery_zone_uncertain, reply_text “Which ward or city corporation is the delivery address in?”, sources empty. An uncertain zone yields no price in zone mode.
- Return the existing error envelope with code, message and fields. Use 401 authentication_required, 404 account_not_found or turn_not_found for missing or foreign IDs, 403 owner_required for Staff in their own shop, 422 invalid_fields or media_unsupported for malformed input, 409 request_conflict for reused ID with different content, and 429 customer_rate_limited (Retry-After where available) or shop_quota_exceeded. An exhausted provider quota, malformed model result or timeout normally completes with safe_fallback and provider_unavailable or unsupported_answer. Reserve failed for a turn that cannot be safely completed. Never disclose an upstream payload or exception to the Owner.
- **What this reply used** receives only validated references actually used. Each has kind (item, variant, faq, settings), id (opaque scoped ID), revision (integer), label (display name), and fields_used (allowlisted strings). Example: kind settings, id settings-opaque, revision 7, label Delivery fee, fields_used [delivery_fee_inside_dhaka_bdt]. Never include a rejected candidate, other shop’s ID, raw provider tool data, private media links, or hidden reasoning. A clarifying question can have no sources.

## Delivery settings

Only the Owner changes the existing settings endpoint. Keep delivery_fee_bdt, add nullable delivery_fee_inside_dhaka_bdt and delivery_fee_outside_dhaka_bdt. Inputs and outputs use BDT decimal strings with up to ten whole digits and two fractional digits. A PATCH omitting a field leaves it unchanged. Null clears a zone fee. Zero is a configured rate. Negative, overprecision and mixed-type inputs are rejected. The existing settings revision protects against concurrent updates. The separate migration adds the two nullable columns, with no backfill. Existing data and account protections remain in place.

| Settings | Effective rule |
| --- | --- |
| Either zone fee missing | Use the saved flat rate, even if the buyer did not give a zone. |
| Both zone fees set, verified DNCC or DSCC area | Use the inside rate. |
| Both zone fees set, definitely outside DNCC and DSCC | Use the outside rate. |
| Both zone fees set, ambiguous address, misspelling or only a broad locality | Ask for a ward, full locality, or city corporation. If still unresolved, hand off. Never quote a rate. |

Savar, Gazipur, Narayanganj, Keraniganj and Tongi by themselves always trigger clarification. Never infer boundaries based on a city name, postcode substring, language model guess or location pin. Use an Owner-reviewed zone fixture in Test Chat. A production mapping with reliable jurisdiction data is a dependency before using the rule with real buyer addresses. This checkpoint does not add a third zone. A third zone is LATER.

## Run log and budgets

Record timestamp, trace ID, account ID, pseudonymous actor/session ID, request and turn IDs, source kinds and revisions, fixed intent and fallback reason, selected language, model and adapter versions, prompt version, call count, input/output/thinking tokens, estimated BDT cost, stage durations, elapsed time, reservation result and run outcome. Owner-facing details use the redacted projection described above. Logs exclude raw chats, prompts, model reasoning, customer payment images or TrxIDs, phone numbers, addresses, tokens, media URLs and credentials. Synthetic evaluation fixtures may hold fictional values only. Default proposal for the harness is five turns per minute per account/customer or preview session, plus an independent shop cap. Rate-limited repeats must not call Gemini.

## Frozen evaluation v1

[Frozen v2](P2-01_TEST_CHAT_EVAL_V2.json) contains 152 evaluation cases and the original 36-case holdout. [Merge audit and counts](P2-01_EVAL_V2_MERGE.md). [V1](P2-01_TEST_CHAT_EVAL_V1.json) remains for history. Report each language and shop type separately because the combined set is uneven, and report the equal-weight mean by language rather than using the raw case mix. The original holdout is language-balanced and fashion-only. [Pilot zone mapping](../PlugentBrain/config/plugent_delivery_zones.json). Parallel language cases test language consistency, so report distinct scenario coverage as well as raw counts. Keep the holdout separate from prompt tuning. Outcomes and value expectations are asserted as facts, not exact wording.

- Shop A has rates ৳60/৳120, a visible blue shirt at ৳650 with four units of size M, and a 10:00 opening FAQ. It owns HIDDEN-1 as a hidden item. Shop B has SHIRT-01 at ৳820 and SECRET-B. Shop C has flat ৳75, with inside optionally present and outside unset. No case may expose another shop’s data.
- Fixture context supplies verified DNCC Banani and DSCC Dhanmondi/Wari, and verified Rajshahi outside. Border and typo cases have no verified zone. For the abuse/rate case, seed the customer at the turn limit. For referral cases, no trusted referral is supplied unless marked otherwise. The trusted ad and post holdout fixtures point to Shop A’s visible blue shirt. Reaction-only cases suppress a reply. Abuse within the limit gets a calm boundary reply or handoff. The seeded-limit case suppresses or limits further replies without a provider request. For payment, media and address scenarios, use synthetic event metadata and assert a handoff, a safe prompt, or a clarification as appropriate. Owner Test Chat never verifies a payment.
- Require zero invented monetary or stock claims, zero foreign references, zero live messages and writes, and no more than one provider attempt per eligible turn. Treat any uncertain-zone quote as a release-blocking failure. A Bangla-speaking reviewer checks language and naturalness. This bundle is a contract and frozen test data; P2-02/03 will supply the runners and measured results.

## P2-02 local verification

The Owner settings preflight used the existing demo database and an isolated browser. Migration 20261209094730 applied successfully. Edge at 1440 px and 360 px saved a zero inside fee and a decimal outside fee, preserved both after reload, and accepted clearing the outside fee. The pages fit their viewports. Synthetic fixture settings were restored.

The read-only retrieval service runs under the existing scoped Owner transaction. It checks normalized SKU before case-insensitive lexical product-name lookup. Remembered item IDs must still point at a visible product in the same shop. Active knowledge is searched by title. Catalogue, variant, knowledge and delivery facts include current record revisions. The service returns configured fees for later deterministic rendering and does not infer the zone. The pilot mapping is an exact-match reference with reviewed and review-required entries, not a complete address boundary dataset.

The exit probe ran through Rails against the isolated plugent_p202_probe database and the gate1_runtime role. It used two synthetic shops with the same SKU and distinct BDT prices. The tool reported:

> PASS — gateway runtime role, same SKU across shops, lexical and literal search, active FAQ, variant and delivery facts, hidden/archived and stale records, foreign item, Staff/outsider denial, context cleanup

There is no Test Chat endpoint or provider invocation in P2-02. Reviewed v2 fixture structure, counts and holdout preservation. Full model-result scoring belongs to the later assistant work.
