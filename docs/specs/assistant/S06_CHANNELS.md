# S06 — Channel adapters, handoff and rendering

**Status:** Proposed mock integration, revision 2, 2026-12-21. Baseline `6b61d8e`. Owner: transport contributor; shared state owned by S02/schema contributor. Depends on S01 decisions and S02 lifecycle. Hybrid retrieval and cache are optional optimizations, not channel prerequisites. Read [shared contracts](CONTRACTS_AND_GATES.md).

## Adapter contract

Adapters implement authenticate/normalize inbound, render a verified decision, send with stable idempotency identity and reconcile receipt. Inbound identity derives from authenticated channel-account/inbox binding, not buyer JSON or model output. Chatwoot conversation IDs remain transport references. Test Chat uses a recording adapter; Messenger/WhatsApp/website use the same core via separate server-configured admission policies. Preserve existing `test_chat` context restriction until a reviewed authenticated buyer context exists. Never grant a buyer Owner membership to reuse the preview endpoint.

`IncomingTurn v1` has account/channel/inbox, external conversation/event ID, sender reference, original text, received UTC time and authenticated receipt reference. Server validates size, supported message type and mapping before enqueue. Endpoint paths and signatures are channel-specific and are to be fixed with provider documentation at the real-integration gate; mock tests cannot prove those APIs. API semantics: authorized admission returns 202 receipt; duplicate same digest returns same receipt without work; conflict 409; unauthenticated 401/403; oversized 413; unsupported media 422; throttled 429 with bounded retry. Never log rejected payloads or send automatic customer errors for forged events.

Handle message echoes, delivery/status events and human replies as separate event types, not buyer questions. Human outgoing reply activates takeover. Verify late/out-of-order events against receipt/event timestamps and sequence; never let an older delivery event resume AI. Owner handoff creates a tenant-scoped task transactionally with waiting state. Replaying the same task creates no duplicate. Buyer text may say “request sent” only after the task is committed; owner-notification delivery has its own receipt. No notification target configured means honest referral with no invented contact. Correcting shop data never automatically messages the old buyer.

## Rendering and channel policy

Store a versioned capability set per adapter: text length, supported formatting, send window, permitted templates, rate limits and receipt/idempotency support. Revalidate these with current channel docs before activation; do not hardcode guessed rules. Render the verified text before acceptance. Escape markup, disable executable links/raw HTML and permit only purpose-published contact links. If splitting is required, keep each price/condition and disclosure together, store ordered parts and reconcile each part. Never truncate a qualifier. A failed part pauses dependent parts and prompts reconciliation rather than resending the whole message.

Window closed, recipient opt-out, account disabled, missing approved template or takeover suppresses/defer sends under explicit reason; no model rewrite may bypass transport policy. Unsupported media receives the configured scope reply only for authenticated events; photo matching/upload remain disabled and rejection tested. Website reconnection requires a scoped expiring authenticated session; never accept an arbitrary conversation ID from a browser. Do not merge channel identities by matching phone/name.

## Integration points and acceptance

Start with existing `FacebookEventsJob`, `Integrations::Facebook::MessageCreator`, `Facebook::SendOnFacebookService`, `preview_turn_job.rb` and the S02 new boundary. Keep Facebook connection modules available; no live endpoint exposure during development. New WhatsApp/website adapters use mocked equivalents until separately authorized. Owner connections page shows opt-in state, takeover, paused/failed delivery and explicit resume; Platform Admin shows queue/rate/error metrics without buyer prose.

| ID | Case | Expected / test destination |
|---|---|---|
| S06-01 | Equivalent authenticated events through four recording/mock adapters | Same facts/decision; differences only in capabilities; new adapter contract shared examples |
| S06-02 | Forged signature, wrong inbox/shop, duplicate/digest conflict and echo | Denial or idempotent receipt; no engine dispatch; ingress request specs |
| S06-03 | Human reply/takeover/resume races and repeated handoff | No late AI send; exact current handoff ID required; S02 job/API tests |
| S06-04 | Rate limit, closed window, partial multi-part send and unknown receipt | Bounded retry/reconciliation; no blind duplicate or fabricated notification |
| S06-05 | Narrow English/Bangla UI, opt-out, photo upload and browser session expiry | Visible state, correct denial and no unauthorized media read |
| S06-06 | Disable channel while queued, delete account then replay event | No send or state resurrection |

Channel enablement defaults off per inbox; rollout records concrete provider version, webhook/receipt proof, send limits and rollback. Rollback disables admission/sends, preserves pending receipts and reconciles in-flight messages before re-enable. Authorized future live tests need a test recipient, explicit caps and private credentials; this spec grants none.
