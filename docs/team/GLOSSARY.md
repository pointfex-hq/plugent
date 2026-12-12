# Glossary

- **RLS** — PostgreSQL rules that limit which rows a shop can read or write. [Runtime grants](../../plan/gate-1/phase1-runtime.sql)
- **Account** — Native Chatwoot record that represents one Plugent shop. [Shop context](../../PlugentBrain/app/services/plugent/shop_context.rb)
- **Owner / Staff** — Native administrator / agent roles with different access. [Sign-off](../../plan/gate-1/API-DB-SIGNOFF.md)
- **SKU** — A shop's product code. [Catalogue model](../../PlugentBrain/app/models/plugent/catalogue_item.rb)
- **Grounding** — Showing only facts supported by the shop's records. [Reply contract](../P2-01_TEST_CHAT_CONTRACT.md)
- **Holdout** — Separate cases held back until the final check. [Evaluation rules](../P2-01_TEST_CHAT_CONTRACT.md)
- **Template-first** — Rails can answer verified questions without Gemini. [Follow-up](../P2-03_FOLLOWUP_REVIEW.md)
- **Handoff** — Pause AI replies and wait for a staff member. [State service](../../PlugentBrain/app/services/plugent/assistant/conversation_state.rb)
- **Gate 1** — Clean build and native inbox proof before team integration. [Go/No-Go](../../plan/gate-1/GO-NO-GO.md)
