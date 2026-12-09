# Architecture at a glance

```mermaid
flowchart LR
  T[Owner test message] --> G[Code guards]
  G --> R[Intent router]
  R --> D[Shop-scoped retrieval]
  D --> P[Rails templates]
  P --> V[Source check and reply]
  P -. optional .-> M[Gemini wording]
  M --> V
  G --> H[Wait for a human]
```

| Piece | Code |
| --- | --- |
| Guards, reply checks, limits | [Grounded reply](../../PlugentBrain/app/services/plugent/assistant/grounded_reply.rb), [budget](../../PlugentBrain/app/services/plugent/assistant/reply_budget.rb) |
| Intent and verified facts | [Router](../../PlugentBrain/app/services/plugent/assistant/router.rb), [retrieval](../../PlugentBrain/app/services/plugent/assistant/retrieval.rb) |
| Customer text, optional Gemini and waiting state | [Templates](../../PlugentBrain/app/services/plugent/assistant/reply_templates.rb), [adapter](../../PlugentBrain/app/services/plugent/assistant/gemini.rb), [conversation state](../../PlugentBrain/app/services/plugent/assistant/conversation_state.rb) |
| Test Chat contract and planned panel | [Contract](../P2-01_TEST_CHAT_CONTRACT.md), [blueprint](../AI_ENGINE_ARCHITECTURE_PLAN.md) |

A shop is the native Chatwoot Account. The Rails service checks membership and Owner status before assigning the shop to the current database transaction. PostgreSQL row-level security adds a second boundary, using a restricted runtime role that cannot bypass the policies. Staff permission and shop isolation are separate checks. [Shop context](../../PlugentBrain/app/services/plugent/shop_context.rb), [restricted grants](../../plan/gate-1/phase1-runtime.sql), [proof](../../plan/evidence/phase1-progress.md).
