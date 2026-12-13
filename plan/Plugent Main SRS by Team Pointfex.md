# Plugent Main SRS by Team Pointfex

> **Requirements baseline. Proposed subphases do not amend requirements.** [Current team status](../docs/team/STATUS.md#start-here) · [Remaining Phase 2 plan](phase-2-remaining.md) · [Open issues](../docs/team/OPEN_ISSUES.md)

**Version 1.3 working baseline · 7 December 2026 · Team Pointfex**

This Markdown is the requirements and acceptance baseline for all four phase plans, MVP demos, handoffs and release checks. It updates the original Word SRS v1.2, which remains archived in the workspace for provenance and original artwork. Existing requirement IDs are preserved, including retired IDs for traceability.

## What changed

- The checked-in PlugentBrain CE fork uses Rails, Vue, PostgreSQL, Redis and Sidekiq in one modular monolith. The team owns source, build and deployment. A/B review the implementation contract in Phase 1.
- Deliver grounded dashboard Test Chat first. Keep catalogue photo matching and verified suggestions. Drop generated virtual try-on.
- Keep timed or indefinite staff takeover. After explicit customer confirmation, create a Pending COD order for owner acceptance.
- Use four evidence-gated phases and the four-track handoff. Gate 1 Go is recorded following an independent pass at `f498779`. Require separate evidence for each phase and deployment. [Architecture](../docs/team/ARCHITECTURE_OVERVIEW.md) · [Team status](../docs/team/STATUS.md) · [Next tickets](../docs/team/OPEN_ISSUES.md#next-tickets-in-dependency-order).

## How to check work against this SRS

For each phase, MVP or handoff, record scoped SRS IDs, the commit and environment, actual evidence, and outstanding work. Apply required acceptance to the phase where the feature ships. Mark deferred or retired IDs explicitly. Keep Gate 1 baseline evidence distinct from Phase 1 catalogue acceptance. Start a review summary with the scope changes, verified results, and pending approvals.

[Requirements map](09-requirements-traceability.md) · [Four-phase delivery plan](README.md) · [Gate 1 results](gate-1/GO-NO-GO.md)

## 1. Introduction
### 1.1 Purpose
This SRS defines a testable baseline for Plugent, an AI assistant that any business selling products or services can connect to its Facebook Page, Instagram account or WhatsApp Business account and switch on without writing code. Its readers are the project team, reviewers, pilot business owners, testers and future maintainers.
### 1.2 Problem statement
Businesses that sell through chat lose orders in the inbox. This creates four problems:
Repeated questions: price, availability, specifications, delivery and services are asked all day, in Bangla, English and Banglish.
Slow replies: outside working hours customers wait, then leave without buying.
Hard to find or picture items: without guided search, interest dies before the order.
Manual ordering: the owner collects details by hand and spends time that could go to the business.
### 1.3 Product goal
Increase the share of customer enquiries that end in an order or booking, improve response time and reduce the time owners spend on repetitive messages. In one chat the customer can go from message → find → confirm → receipt.
### 1.4 Success measures

| Measure | Target |
| --- | --- |
| Time for a new business to connect, configure, test and go live | About 10 minutes under normal setup conditions, after platform approvals are in place |
| Average first reply time (text) | Under 10 seconds, where platform and model conditions allow |
| Routine questions answered without the owner | At least 70% (P) |
| Customer enquiries converted to orders or bookings | Baseline in pilot week 1, then improve (P) |
| Order rate of customers who use photo matching vs. other customers | Measured and compared |
| Orders and bookings confirmed through chat per week | Tracked per business type |
| Handoffs answered within the expected response time | At least 90% within 30 minutes in business hours (P) |
| Confirmed orders that get a correct confirmation and receipt | 100% in acceptance testing (P) |

### 1.5 Conventions and priorities

| Priority | Meaning |
| --- | --- |
| MUST | Required for acceptance of version 1 |
| SHOULD | Planned for version 1; may move if MUST items are not stable |
| COULD | Extension after the first release |
| WON'T | Explicitly excluded from version 1 |

Requirement IDs: FR = functional, NFR = non-functional, DATA = data rule, IF = interface, CP = content and privacy, UC = use case, AC = acceptance criterion, TC = test case. "Shall" marks a testable requirement. Priorities are proposed by this SRS.

### 1.6 Reference baseline
Plugent: Project Proposal, by Sifat and Pramit.
Plugent idea pitching slides (the first three slides of the supplied deck).
QuantumTech SRS (Team Beryllium), used as a structural template only.
IEEE 830 / ISO/IEC/IEEE 29148 SRS structure guidance.
Meta developer documentation for Messenger, Instagram and WhatsApp (checked 5 Dec 2026; listed in 12.4).
AiPraktor (aipraktor.com) and Riverborn (riverborn.com), cited by the proposal as product and engineering references; not independently reviewed for this SRS.
## 2. Product Overview and Scope
### 2.1 Concept
Plugent is agentic AI, not a scripted chatbot. It understands what the customer wants, decides the next step, calls a fixed tool that works on verified business data, and carries a multi-step job from a question to a confirmed order. The owner sees every conversation, order, booking and metric on one web dashboard and can step in at any moment. The same product serves a clothing store, tech shop, restaurant, beauty business or service provider; only the setup differs.

| Area | General chatbot | Plugent |
| --- | --- | --- |
| Understanding | Fixed scripts and keywords | Understands intent, asks follow-ups, remembers the conversation |
| Answers | Generic or pre-written | Only from verified business data; never invents |
| Finding products | A list or link | Asks budget, size, colour, style; recognises items from photos |
| Product discovery | Fixed suggestions | Photo-to-catalogue matching and verified item suggestions |
| Buying | A person must take the order | Collects details, checks stock, shows total, confirms and sends receipt |
| When stuck | Repeats or goes silent | Hands over with context, pauses AI, returns when ready |

### 2.2 Release scope

| IN VERSION 1 | OUT / LATER |
| --- | --- |
| Setup wizard, business type templates, no-code go-live | Advanced billing and subscriptions |
| Messenger, Instagram and WhatsApp Business connection | Additional messaging and social platforms |
| Flexible catalogue (products and services), CSV import, business knowledge | Advanced CRM |
| Multilingual chatbot: Bangla, English, Banglish | Broadcast campaigns |
| Smart discovery, photo recognition, suggestions | Automated courier booking and parcel tracking |
|  | Virtual try-on and generated previews |
| Order and booking in chat with receipt / invoice; Cash on Delivery | Automatic dispatch of parcels by the AI |
| Dashboard: inbox, orders, customer history, catalogue, settings | Expanded team management (beyond Owner and Staff) |
| Human handoff, takeover, notifications | Native mobile app (P) |
| Automated follow-up within platform rules; analytics |  |

### 2.3 MVP definition of done
A pilot owner sets up a business and switches the assistant on. A customer messages it, asks a question, finds an item, confirms a Cash on Delivery order and receives an order number and receipt in the chat. The owner sees the order and the conversation on the dashboard and can take over the chat. This works for at least two different business types without runtime-breaking errors.
## 3. Stakeholders, Users and Constraints
### 3.1 Roles

Customers browse, ask questions, order or book. Owners configure and operate their business. Staff handle conversations and orders within authorized account permissions. Plugent platform admins operate the service. Pilot owners and project reviewers accept their assigned milestones. See §10 for delivery ownership.

### 3.2 User profiles
Customer: mostly on a phone, writes short messages in Bangla, English or Banglish, may send photos or screenshots. Needs no account or app besides the messaging app.
Owner: not a programmer; needs a simple dashboard that also works in a phone browser.
Staff: handles waiting conversations and order status; needs clear handoff reasons.
### 3.3 Constraints
The team-owned PlugentBrain CE fork runs as a Ruby on Rails and Vue modular monolith with PostgreSQL, Redis, Sidekiq, and private storage. Native Account membership authenticates and scopes dashboard access. New tenant tables require PostgreSQL RLS and a restricted runtime role. AI providers sit behind an internal adapter. Build and runtime must not depend on hosted Chatwoot services or paid features.
24-hour window: on Messenger and Instagram, standard replies are allowed for 24 hours after the customer's message (some ad entry points allow longer). A Human Agent tag lets a person, not the bot, reply for up to 7 days and needs app approval.
WhatsApp: free-form replies are allowed only inside the 24-hour customer service window; outside it only approved templates can be sent.
WhatsApp cost: verify current Meta pricing, allowances and billing setup for each pilot market before budgeting. Track AI model costs separately.
WhatsApp AI policy: general-purpose AI assistants are not allowed on the Business Platform; Plugent shall stay limited to each business's sales and support.
Approvals: serving other businesses needs Meta business verification and App Review (advanced access); WhatsApp onboarding additionally uses Tech Provider onboarding and Embedded Signup.
Version 1 takes Cash on Delivery only. Packing, courier booking and delivery stay with the business.
Customer photos and conversations are personal data and must be protected.

### 3.4 Ownership

See the four-track ownership in §10 and the [Phase 1 assignment matrix](01-foundation.md).

## 4. Functional Requirements
Each requirement has an ID, a priority, a testable statement and the planned evidence of acceptance.
### 4.1 Business setup and plug-and-play

| ID | Priority | Requirement (the system shall…) | Acceptance evidence |
| --- | --- | --- | --- |
| FR-01 | MUST | Account and business: let an owner register, sign in and create a business; keep every record tied to that business. | Two test businesses cannot see each other's data. |
| FR-02 | MUST | Templates: offer fashion, electronics, food, beauty, services and other templates with starting fields, tone, workflows and sample replies. | Each template pre-fills its fields and samples. |
| FR-03 | MUST | Flexible catalogue: manage products and services with custom fields, variants, images, price and stock; add, edit and hide items. | A shirt (size, colour), laptop (RAM, warranty) and haircut (duration) can all be saved. |
| FR-04 | MUST | CSV import: import items from CSV and flag missing prices, images and required fields before go-live. | A faulty file lists each bad row and reason. |
| FR-05 | MUST | Business knowledge: store policies, hours, delivery rules, FAQs and other text the assistant may answer from. | A new FAQ is used in the next test reply. |
| FR-06 | MUST | Platform connection: connect a Facebook Page, Instagram professional account and WhatsApp Business number through guided setup and show each connection's status. | Test message round trip on each channel; errors show the action needed. |
| FR-07 | MUST | Owners configure language, tone, delivery charges, order fields, takeover duration and assistant instructions without code. | A changed delivery charge appears in the next order total. |
| FR-08 | MUST | Test and go live: let the owner chat with a preview assistant, test setting changes before applying them, and switch the assistant on or off. | Preview messages create no real orders; off means no automated replies. |

### 4.2 Automated chatbot

| ID | Priority | Requirement (the system shall…) | Acceptance evidence |
| --- | --- | --- | --- |
| FR-09 | MUST | Reply on all channels through the connected Messenger, Instagram and WhatsApp accounts. | The same question is answered on each channel. |
| FR-10 | MUST | Languages: understand and reply in Bengali, English and mixed Banglish, following the customer's language. | Pass the 3-language test set. |
| FR-11 | MUST | Grounded answers: look up item names, prices, specifications, sizes, colours, stock, delivery charge, hours and policies before answering. | Replies match database values exactly. |
| FR-12 | MUST | No invention: never invent prices, stock, specifications or policies; if data is missing or uncertain, say so and offer a handoff. | Questions about absent data produce no made-up value. |
| FR-13 | MUST | Item cards: show photos, price and key details as product cards or image messages, adapted to each channel. | Cards render on all three channels. |
| FR-14 | MUST | Memory: remember recent conversation history so follow-up questions work without repetition. | "What about in black?" refers to the last item. |
| FR-15 | MUST | Safe actions: use only fixed tools with validated, business-scoped inputs for lookups, orders and invoices; the model shall have no unrestricted database access and shall not dispatch orders. | Prompt-injection tests cannot change prices or read other data. |
| FR-16 | MUST | Bot disclosure: tell the customer it is an automated assistant where law or platform policy requires, and again after a return from a human. | Disclosure appears in the first and returned chat when enabled. |

### 4.3 Discovery, recognition and suggestions

| ID | Priority | Requirement (the system shall…) | Acceptance evidence |
| --- | --- | --- | --- |
| FR-17 | MUST | Smart discovery: ask relevant questions (category, budget, colour, size, specifications, style) and recommend a small set of suitable items from the catalogue. | No more than 5 (P) items, all matching stated limits. |
| FR-18 | MUST | Photo recognition: analyse an uploaded screenshot or photo and search the catalogue for the same or similar items. | Measured on a labelled pilot photo set. |
| FR-19 | MUST | Code / name match: find items by product code or name. | Known codes return the correct item. |
| FR-20 | MUST | No match: clearly say when nothing suitable exists. | An unrelated photo gives no invented product. |
| FR-21 | WON’T | Wear mode dropped from the active release. | Excluded from release acceptance. |
| FR-22 | WON’T | Place mode dropped from the active release. | Excluded from release acceptance. |
| FR-23 | WON’T | Generated preview controls dropped from the active release. | Excluded from release acceptance. |
| FR-24 | WON’T | Variant preview dropped from the active release. | Excluded from release acceptance. |
| FR-25 | MUST | Suggestions: recommend matching items only from the catalogue, using pairing rules, attributes and variants, with photos and prices. | Every suggestion exists and is available. |
| FR-26 | WON’T | Combination preview dropped from the active release. | Excluded from release acceptance. |
| FR-27 | MUST | Usage limits: limit model and photo matching use per customer and per business, track consumption and show it to the owner. | Request over the limit is politely refused and logged. |

### 4.4 Orders, bookings and receipts

| ID | Priority | Requirement (the system shall…) | Acceptance evidence |
| --- | --- | --- | --- |
| FR-28 | MUST | Collect details: gather the business's required fields; by default item, variant, quantity, name, phone and delivery address. | Only missing fields are asked again. |
| FR-29 | MUST | Booking: for services, also collect date, time and booking details and create a booking request. | A booking request appears on the dashboard. |
| FR-30 | MUST | Check and total: verify items, price and stock on the server, add the delivery charge and show a full summary. | Totals equal database values. |
| FR-31 | MUST | Confirm first: create the order only after the customer explicitly confirms the summary. | No confirmation, no order. |
| FR-32 | MUST | Create once: automatically create the order with a unique number, reduce stock in the same transaction and send a confirmation in chat; repeated messages or webhooks shall not duplicate it. | Duplicate and last-item tests pass. |
| FR-33 | MUST | Receipt / invoice: generate and send a digital receipt with order number, items, variants, quantities, price breakdown, delivery charge and total. | Receipt matches the stored order. |
| FR-34 | MUST | Payment: support Cash on Delivery only in version 1. | No online payment details are requested. |
| FR-35 | MUST | Order status: let owner or staff view, search and update status (Pending, Confirmed, Shipped, Delivered, Cancelled) along the rules in 7.8, with a link to the source conversation. | Invalid changes are blocked; history is logged. |

### 4.5 Dashboard, customers, handoff and analytics

| ID | Priority | Requirement (the system shall…) | Acceptance evidence |
| --- | --- | --- | --- |
| FR-36 | MUST | Unified inbox: read and manage conversations from all channels, with customer details, photos and history. | All three channels appear in one list. |
| FR-37 | SHOULD | Customer history: show a timeline of conversations, enquiries, interests, orders, bookings and follow-ups; link identities across platforms only where a reliable match exists. | Timeline is complete; no wrong merges. |
| FR-38 | MUST | Catalogue and knowledge screens: add, edit, hide and import items and edit business information. | A hidden item is no longer offered. |
| FR-39 | MUST | Handoff: detect complaints, refund requests, uncertain answers and requests for a person; pause AI for that conversation and notify owner or staff. | Each trigger pauses AI. |
| FR-40 | MUST | Take over and return: let a person reply, return the chat to AI, set a takeover duration with automatic return, or keep it under human control. | No AI reply while a human holds the chat. |
| FR-41 | MUST | Waiting list: highlight waiting conversations with reason, waiting time and remaining reply window. | Waiting time updates; closed windows are marked. |
| FR-42 | SHOULD | Analytics: show conversations, orders, revenue, conversion rate, best-selling items, photo matching usage and peak message hours. | Figures match a known test data set. |
| FR-43 | MUST | Roles: support Owner and Staff access; only the owner changes settings and connections. | Staff cannot open settings. |

### 4.6 Automated customer follow-up

| ID | Priority | Requirement (the system shall…) | Acceptance evidence |
| --- | --- | --- | --- |
| FR-44 | SHOULD | Lead detection: identify interested customers who did not order or book and mark them hot (started an order) or warm (asked price, stock or used photo matching) (P). | Test journeys receive the right label. |
| FR-45 | SHOULD | Configurable messages: let the owner write follow-up messages and timing. | The chosen text is sent. |
| FR-46 | MUST | Policy guard: when follow-up is used, send only if the platform window, template and opt-in rules permit. | Out-of-window free-form messages are blocked. |
| FR-47 | MUST | Stop and record: stop on order, booking or opt-out, and log all follow-up activity. | No message after opt-out. |

### 4.7 Use cases

| Use case | Actor / precondition | Main flow / alternative | Result and trace |
| --- | --- | --- | --- |
| UC-01 Set up and go live | Owner; has platform accounts | Create business → template → catalogue and knowledge → connect → configure → test → switch on. Alt: missing data or permission is shown with the fix. | Assistant live. FR-01–FR-08 |
| UC-02 Manage catalogue and knowledge | Owner signed in | Add, edit, hide or import → save. Alt: invalid rows are rejected with reasons. | Verified data. FR-03–FR-05, FR-38 |
| UC-03 Ask a question | Customer; assistant on | Message → lookup → grounded reply. Alt: data missing → say so and offer handoff. | Accurate answer. FR-09–FR-16 |
| UC-04 Find a product | Customer | Answer guiding questions, or send photo / code → item cards. Alt: no match is stated. | Short matched list. FR-17–FR-20 |
| UC-05 Catalogue suggestions | Customer seeks related items | Recommend only available matching items from the current business. | FR-25, FR-27 |
| UC-06 Place order or booking | Customer; item selected | Give details → review summary → confirm → receipt. Alt: out of stock or no confirmation creates nothing. | One order or booking. FR-28–FR-34 |
| UC-07 Hand off and take over | Customer, owner or staff | Trigger → AI pauses → notify → human replies → return to AI. Alt: keep under human control. | Issue handled. FR-39–FR-41 |
| UC-08 Manage orders | Owner or staff | Search → open → confirm, ship, deliver or cancel. Alt: invalid change blocked. | Status logged. FR-35, FR-43 |
| UC-09 Follow up leads | Owner; opt-in rules met | Review leads → system sends permitted message. Alt: not permitted → nothing sent. | Logged follow-up. FR-44–FR-47 |
| UC-10 View analytics | Owner signed in | Open analytics → choose period. | Business metrics. FR-42 |

## 5. External Interfaces and Data
### 5.1 User interface screens

| Screen | Purpose | Main elements |
| --- | --- | --- |
| S-01 Sign in / sign up | Secure access | Email, password, reset link |
| S-02 Setup wizard | Go live without code | Type, catalogue, knowledge, connect, configure, test; progress bar |
| S-03 Inbox | Handle all chats | Conversation list with platform and mode, message thread, handoff reason, Take over / Return to AI |
| S-04 Orders and bookings | Run fulfilment | Status filters, search, order detail, source chat link |
| S-05 Customers | Know each customer | Profile, platform identities, timeline, opt-out |
| S-06 Catalogue | Manage items | List, add / edit, variants, images, CSV import, warnings |
| S-07 Knowledge | Manage business facts | Policies, hours, delivery rules, FAQs |
| S-08 Follow-ups | Recover interest | Hot / warm leads, message setup, send log |
| S-09 Analytics | See results | Orders, revenue, conversion, best sellers, photo matching usage, peak hours |
| S-10 Settings and AI | Control behaviour | Language, tone, delivery charge, instructions, test chat, usage, connections, staff |
| C-01 Customer chat | Inside Messenger, Instagram or WhatsApp | Text, item cards, photo upload, order summary, receipt |

### 5.1.1 UI flows

Use the screen and workflow descriptions here and the phase-specific acceptance cases. The Word draft preserves the original mockups.

### 5.2 Design direction (P)
Look: clean, light and simple, with one clear main action on each screen.
Colour: Navy #17365D for navigation and headings, Blue #2E74B5 for actions, light blue #EAF1F9 for selection; green, amber and red only for status, always with a text label.
Type: one readable sans-serif family with a Bangla-capable companion font.
Layout: dashboard usable from 360 px phone width to desktop.
Chat tone: short, polite messages in the customer's language; tone set by the owner.
### 5.3 Software and platform interfaces
IF-01 Facebook Messenger: Messenger Platform webhooks and Send API; Page messaging permission with advanced access for other businesses' Pages. An automated bot must respond within 30 seconds under Meta's responsiveness rule.
IF-02 Instagram: Instagram Messaging API for professional (business or creator) accounts, with the matching messaging permission and App Review.
IF-03 WhatsApp: WhatsApp Business Platform (Cloud API (P)); webhooks, approved templates, per-business billing, Embedded Signup for onboarding.
IF-04 Language model: vision-capable LLM API for messages and photos, called only from the backend.
IF-05 (retired). The virtual try-on provider interface is out of scope.
IF-06 PostgreSQL with enforced RLS on new tenant tables and private storage behind tenant-checked access. Use native Account membership and a separate restricted database runtime role.
IF-07 Authenticated Vue dashboard and Rails API over HTTPS, with account scope derived from verified membership.
IF-08 Notifications: dashboard alerts (MUST); email or push to owner / staff (SHOULD) (P).
IF-09 Browsers: latest two versions of Chrome, Edge, Firefox and Safari, including Chrome on Android (P).
IF-10 CSV import: UTF-8 file with a downloadable template per business type (P).
### 5.4 Logical data schema

| Entity | Important fields | Rules |
| --- | --- | --- |
| Business | name, type, template, language, tone, delivery charge, AI instructions | Owner of all business records |
| User | name, email, role | Role is Owner or Staff |
| PlatformAccount | platform, external id, token, status | Ownership verified; token encrypted |
| CatalogueItem / Variant | kind, category, custom fields, images, price, stock, visible | Price above 0; stock not negative |
| KnowledgeEntry | title, text, updated_at | Only active entries are used |
| Customer / CustomerIdentity | name, phone, address, platform user id, opted_out | One identity per platform user per business |
| Conversation / Message | channel, mode (AI / waiting / human), sender, type, content, time | Platform message id unique (no duplicates) |
| AIRequest | kind (chat or photo matching), input, result, status, cost | Counts toward usage limits |
| Handoff | reason, waiting_since, assigned user, resolved_at | Kept for response-time reports |
| Order / OrderItem | number, items, unit price, quantity, delivery charge, total, status | Price and name copied at order time; total = items + delivery |
| OrderStatusLog | from, to, user, time, note | Append-only |
| Booking | service, date, time, details, status | Requested → Confirmed → Completed, or Cancelled (P) |
| Invoice | number, order id, file | One per order; unique number |
| FollowUp | lead level, message, status, sent_at | Never sent to opted-out customers |

Data rules
DATA-01 Separation: every business-owned record carries a business id and is protected by row-level security.
DATA-02 Money: amounts are stored in BDT with exact decimal or whole-taka types, never floating point (P).
DATA-03 Stock safety: stock is checked and reduced in the transaction that creates the order; cancellation returns it (P).
DATA-04 Snapshots: later catalogue edits do not change past orders or receipts.
DATA-05 Time: stored in UTC and shown in Bangladesh time (P).
DATA-06 Retention: customer photos are deleted after 30 days (P) unless the business and customer need them longer.
DATA-07 Backup: database backed up daily (P).
### 5.5 Content, permissions and safety

| ID | Area | Rule |
| --- | --- | --- |
| CP-01 | Verified claims | Prices, stock, specifications and policies come only from data the business entered and is responsible for. |
| CP-02 | Photo results | Describe photo results as catalogue matches or suggestions and disclose uncertainty. |
| CP-03 | Customer photos | Tell customers how a photo is used, store it privately, limit access and delete it on request. |
| CP-04 | Sensitive images | Reject unsuitable or sensitive inputs under the approved photo policy and give a safe fallback. |
| CP-05 | Data collected | Only what is needed for chat, order or booking. Never ask for card numbers, PINs or one-time codes. |
| CP-06 | Deletion | Provide a process to delete a customer's data; legally needed order records keep minimum fields. |
| CP-07 | Messaging consent | Respect opt-outs and platform windows; no unsolicited promotion. |
| CP-08 | Third parties | Disclose that messages and photos are processed by AI providers; check their data-use and retention terms. |
| CP-09 | Product images | Businesses confirm they have the right to use uploaded images. |
| CP-10 | Legal check | Before real sales, check privacy and online-selling rules with a qualified adviser. This SRS is not legal advice. |

## 6. Non-Functional Requirements
Targets are proposed (P) unless the proposal states them. Results must be proven in testing.

| ID | Attribute | Testable target |
| --- | --- | --- |
| NFR-01 | Reply speed | Average first text reply under 10 seconds (proposal); at least 95% within 30 seconds on a 100-message test. |
| NFR-02 | Deferred | The generated-preview timing target was retired with virtual try-on. | Measure photo-discovery latency under the Phase 2 evaluation. |
| NFR-03 | Setup | A first-time user completes setup with 20 prepared items in about 10 minutes (proposal), excluding Meta approval time. |
| NFR-04 | Accuracy | Zero invented prices, stock or policies in a 100-question grounded test set. |
| NFR-05 | Reliability | In 100 duplicate, retry and concurrency tests: one order per confirmation, no negative stock, no lost message. |
| NFR-06 | Availability | Monthly uptime of backend and dashboard at least 99.0%, excluding announced maintenance. |
| NFR-07 | Tenant isolation | 100% of cross-business read and write attempts fail. |
| NFR-08 | Security | HTTPS everywhere; webhook signatures verified; secrets and tokens never in client code or logs; native identity and tenant-scoped authorization. |
| NFR-09 | AI safety | Prompt-injection test messages and images cannot trigger actions outside the fixed tools or reveal other data. |
| NFR-10 | Privacy | Photos and files only through expiring links; deletion request completed within 7 days. |
| NFR-11 | Usability | At least 4 of 5 test owners finish setup, takeover and order update without help. |
| NFR-12 | Compatibility | Core journeys pass on all three channels and the browsers in IF-09, from 360 px width. |
| NFR-13 | Scalability | Handle 50 concurrent conversations across businesses without losing messages. |
| NFR-14 | Cost control | 100% of AI calls logged with business, customer and estimated cost; limits enforced. |
| NFR-15 | Recovery | Restore a backup in a test environment before launch and match order counts and totals. |
| NFR-16 | Maintainability | Documented setup and environment variables; build, lint and tests pass before release; model providers replaceable behind interfaces. |

## 7. System Models and Workflows
### 7.1 System context
Customers never open Plugent directly; they chat in the app they already use. Courier delivery and cash collection happen outside the system.

### 7.2 Component architecture

Use the [Plugent architecture](../docs/team/ARCHITECTURE_OVERVIEW.md) for component boundaries, the typed Interpreter, effective feature settings, and rollout. The Rails modular monolith owns account scope, verified business data, handoff and confirmed transactions. Vue, channel adapters, and optional compute or provider adapters use the backend’s validated contracts.

### 7.3 How every message flows
A customer messages the business; the platform sends it to Plugent by webhook.
The backend verifies it and ignores duplicates.
It identifies the business and customer and loads settings, catalogue, knowledge and history.
If a human holds the chat, the AI stays silent; otherwise the agent decides the next step.
A fixed tool runs on verified data, and the reply goes back on the same channel.
The conversation is saved for the dashboard.

### 7.4 Go-live workflow
The owner goes from sign-up to a live assistant in eight steps, and can return to fix data before switching on.

### 7.5 Discovery and recognition workflow

Validate photo input, search visible items scoped to the business, and return verified matches or a no-match fallback. Apply quotas and retention rules.

### 7.6 Order and booking workflow
Nothing is created until the customer confirms a complete, checked summary.

### 7.7 Human handoff workflow

The default takeover duration is 60 minutes (P). If a customer is still waiting when the platform window is closing, the dashboard warns staff.
### 7.8 Order status states

Pending: the customer has confirmed; the order exists, stock is reduced, and the chat confirmation and receipt are sent.
Confirmed: the owner has accepted it for fulfilment.
Shipped: the business has handed it to a courier or is delivering it.
Delivered: final state; cash on delivery is collected.
Cancelled: final state, allowed from Pending, Confirmed or Shipped with a reason; stock is returned (P).
Steps cannot be skipped or reversed (P). Every change is logged.
### 7.9 Follow-up workflow

## 8. Prioritization and Acceptance Criteria
### 8.1 Release acceptance checklist

| ID | Pass criteria | Trace |
| --- | --- | --- |
| AC-01 | A new business is set up from a template, imports a catalogue, connects accounts, tests and goes live. | FR-01–FR-08; NFR-03 |
| AC-02 | Questions in Bangla, English and Banglish are answered from verified data on all channels; missing data is admitted. | FR-09–FR-16; NFR-01, NFR-04 |
| AC-03 | Guided discovery, photo, code and no-match cases behave correctly. | FR-17–FR-20 |
| AC-04 | Catalogue suggestions show available records and retained model and photo matching limits are enforced. | FR-25, FR-27; NFR-14 |
| AC-05 | Orders and bookings are created only after confirmation, exactly once, with correct totals and receipt. | FR-28–FR-34; NFR-05 |
| AC-06 | Order statuses, inbox, history, catalogue screens and roles work. | FR-35–FR-38, FR-43 |
| AC-07 | Every handoff trigger pauses AI; takeover, return and waiting list work. | FR-39–FR-41 |
| AC-08 | When analytics ships, figures match test data. Whenever follow-ups are enabled, they obey channel windows, opt-outs and stop rules. | FR-42, FR-44–FR-47 |
| AC-09 | Isolation, security, privacy and AI-safety tests pass. | NFR-07–NFR-10 |
| AC-10 | Remaining non-functional targets have recorded evidence; no open Blocker or High defect. | Section 6; 9.4 |
| AC-11 | At least two pilot businesses of different types run end to end; required Meta approvals are granted. | 2.3; 11.3 |

### 8.2 Deferred backlog

| ID | Item | Priority | When it can be added |
| --- | --- | --- | --- |
| BL-02 | Follow-up (FR-44, FR-45), analytics (FR-42), customer timeline (FR-37) | SHOULD | After all MUST items pass |
| BL-04 | Online payments, courier booking, parcel tracking | WON'T (v1) | Later version |
| BL-05 | Broadcasts, advanced billing and CRM, more platforms, expanded team management | WON'T (v1) | Later version |

Backlog rules: MUST items come first. If a phase is late, SHOULD items move first and the pilot owners are told. Scope changes after a phase demo are recorded here before work starts.
## 9. Quality Assurance and Traceability
### 9.1 Verification approach
Unit tests for validation, totals and status rules; integration tests for webhooks, orders, receipts and handoff; AI evaluation sets for grounded answers, languages and photo matching; security and isolation tests; manual tests in all three messaging apps; and a usability test with pilot owners. Record build, device, tester, date, expected and actual result, evidence and defect ID. The cases below are planned, not completed.
### 9.2 Test cases

| Test | Steps / input | Expected outcome | Requirement |
| --- | --- | --- | --- |
| TC-01 | Create two businesses; try to read each other's data. | All attempts fail. | FR-01; NFR-07 |
| TC-02 | Pick a template and import a CSV with missing prices and images. | Template applied; bad rows flagged. | FR-02–FR-04 |
| TC-03 | Connect each channel and send a test message. | Reply on the same channel; status shown. | FR-06, FR-09 |
| TC-04 | Change delivery charge and FAQ; preview; apply; switch off. | Preview creates nothing; new values used; off stops replies. | FR-05, FR-07, FR-08 |
| TC-05 | Ask price and stock in Bangla, English, Banglish; then "in black?" | Correct data, same language, context kept. | FR-10, FR-11, FR-13, FR-14; NFR-04 |
| TC-06 | Ask about data that does not exist; send injection text. | No invention or unauthorized action. | FR-12, FR-15; NFR-09 |
| TC-07 | Discovery by budget; known photo; code; unrelated photo. | Suitable short list; correct match; honest no-match. | FR-17–FR-20 |
| TC-08 | Exceed model or photo matching quotas. | Correct refusal, no over-quota processing and usage logged. | FR-27; NFR-14 |
| TC-09 | Ask what goes with a selected product. | Only available items in that business are suggested. | FR-25 |
| TC-10 | Order two items; omit phone; review; do not confirm. | Phone asked; correct total; nothing created. | FR-28, FR-30, FR-31 |
| TC-11 | Confirm twice; replay webhook; race for last item. | One order; stock never negative. | FR-32; NFR-05 |
| TC-12 | Check receipt and payment steps; book a service. | Receipt matches; COD only; booking shown. | FR-29, FR-33, FR-34 |
| TC-13 | Move statuses, including an invalid jump; open source chat. | Rules enforced and logged. | FR-35 |
| TC-14 | Send a refund complaint; take over; let timer end; keep with human. | AI paused, staff alerted, returns only as set. | FR-39–FR-41 |
| TC-15 | Review inbox, timeline, catalogue hide; sign in as Staff. | Data complete; Staff restricted. | FR-36–FR-38, FR-43 |
| TC-16 | Compare analytics with a fixed data set. | Figures match. | FR-42 |
| TC-17 | Create leads; opt out; close the window; check disclosure. | Correct labels; blocked sends; logs; disclosure shown. | FR-16, FR-44–FR-47 |
| TC-18 | 100-message timing and photo discovery metrics; 50 concurrent chats. | NFR targets met. | NFR-01, NFR-13 |
| TC-19 | Inspect logs, links and secrets; delete a customer; restore backup. | No leaks; deletion and restore succeed. | NFR-08, NFR-10, NFR-15 |
| TC-20 | Owner usability session on phone and desktop with 20 items. | Setup and usability targets met. | NFR-03, NFR-11, NFR-12 |

### 9.3 Traceability matrix

| Feature area | Requirements | Use cases | Acceptance | Tests |
| --- | --- | --- | --- | --- |
| Setup and go-live | FR-01–FR-08 | UC-01, UC-02 | AC-01 | TC-01–TC-04 |
| Chatbot | FR-09–FR-16 | UC-03 | AC-02 | TC-03, TC-05, TC-06, TC-17 |
| Discovery | FR-17–FR-20 | UC-04 | AC-03 | TC-07 |
| Catalogue suggestions and quotas | FR-25, FR-27 | UC-05 | AC-04 | TC-08, TC-09 |
| Orders and bookings | FR-28–FR-35 | UC-06, UC-08 | AC-05, AC-06 | TC-10–TC-13 |
| Dashboard and handoff | FR-36–FR-43 | UC-07, UC-08, UC-10 | AC-06–AC-08 | TC-14–TC-16 |
| Follow-up | FR-44–FR-47 | UC-09 | AC-08 | TC-17 |
| Quality attributes | NFR-01–NFR-16 | All | AC-09, AC-10 | TC-05, TC-06, TC-08, TC-11, TC-18–TC-20; uptime and build checks |

### 9.4 Defect severity

| Class | Definition | Release treatment |
| --- | --- | --- |
| Blocker | Crash, order lost or duplicated, wrong total, cross-business data leak | Must fix |
| High | Invented price or stock, AI replies during takeover, missed notification, policy violation | Must fix |
| Medium | Fault on one channel or device with a workaround | Fix if time |
| Low | Minor visual or wording issue | Backlog |

## 10. Work Breakdown Structure (WBS), Schedule and Budget
### 10.1 Four phases and ownership

| Phase | Outcome and acceptance reference | Plan |
| --- | --- | --- |
| 1 | Foundation, tenant isolation, catalogue, Bangla CSV, knowledge and resumable setup. Prove the first thin slice before expanding. | [Phase 1](01-foundation.md) |
| 2 | Grounded dashboard Test Chat in Bangla, English and Banglish with catalogue and photo discovery, safe fallbacks and quotas. | [Phase 2](02-ai-product-discovery.md) |
| 3 | Approved Messenger, Instagram and WhatsApp paths, unified Inbox and SRS handoff with waiting alerts, timed expiry and explicit resume. | [Phase 3](03-meta-inbox-handoff.md) |
| 4 | Explicit COD confirmation, booking, receipts, transactional stock or slot handling, and two-business pilot. | [Phase 4](04-orders-pilot.md) |

Track A owns lead, infrastructure and release. B owns database, authorization and private media. C owns Rails API and domain behavior. D owns Vue and browser acceptance. Record actual names and reviewers before assigning work. Set dates using availability, dependencies, independent Gate 1 reproduction and channel approvals.

### 10.5 Budget
The proposal gives no cost figures, so none are invented here. Fill the amounts after getting current price lists.

| Cost item | How it is charged | Estimate (BDT) |
| --- | --- | --- |
| Language and vision model API | Per use (tokens and images) | To be quoted |
| WhatsApp messages | Per delivered service and template message, by market | Check Meta rate card |
| Backend and dashboard hosting | Monthly or free tier | To be quoted |
| PostgreSQL and private storage | Free tier or monthly plan | To be quoted |
| Domain and business verification needs | Yearly / one-off | To be quoted |
| Contingency | 15% of the total (P) | Calculated |

## 11. Risks, Assumptions and Dependencies
### 11.1 Risks

| Risk | Likelihood | Impact | Mitigation |
| --- | --- | --- | --- |
| Meta verification or App Review delayed or refused | Medium | High | Begin in Phase 1, develop with test accounts and launch approved channels first |
| WhatsApp per-message charges raise running cost | High | Medium | Combine replies into fewer messages; show cost; set limits; price it into the service |
| Wrong or invented answers | Medium | High | Database tools only; evaluation set; handoff when uncertain |
| Messy catalogues | High | Medium | Templates, import checks and go-live warnings |
| Customer photo or data exposure | Low | High | Private storage, access control, retention limit, deletion |
| Cross-business data access | Low | High | Row-level security and automated isolation tests |
| Handoff missed or AI interrupts a human | Medium | High | Pause flag checked before every send; waiting list and alerts |
| AI and photo matching cost too high | Medium | High | Per-customer and per-business limits; usage dashboard |
| Wrong automated orders | Medium | High | Full summary, explicit confirmation, validation, unique number |
| Platform policy or pricing changes | High | Medium | Keep channel rules in one module; review Meta changelogs monthly |
| Uneven workload or members blocking each other | Medium | High | Named owner and reviewer per area; agree APIs early; weekly check-in; reassign quickly; MUST items first |

### 11.2 Assumptions
Pilot businesses provide catalogue data, business information and photos.
Businesses have, or can create, the needed Facebook Page, Instagram professional account and WhatsApp Business account.
The business packs, ships and collects payment itself.
Suitable model and photo matching services are available within the approved budget.
### 11.3 Dependencies
Meta approvals, permissions, messaging rules and pricing.
Model provider availability and terms.
PostgreSQL, private storage and hosting availability.
Pilot owners' time for testing and feedback.
## 12. Appendices
### 12.1 Glossary

| Term | Meaning |
| --- | --- |
| Agentic AI | AI that decides the next step and uses tools to complete a multi-step task |
| Banglish | Bangla written or mixed with English in Latin letters |
| COD | Cash on Delivery |
| Webhook | A message a platform sends to our server when an event happens |
| RLS | Row-level security: database rules that limit which rows a user can access |
| LLM | Large language model |
| Handoff | Passing a conversation from AI to a person |
| Service window | The period after a customer message in which a business may reply freely |
| Template message | A pre-approved message type usable outside the window |
| MVP | Minimum Viable Product |
| SRS / WBS | Software Requirements Specification / Work Breakdown Structure |

### 12.2 Open items to confirm
At least two pilot businesses of different types, with their catalogue data, information and photos.
Model and photo matching provider shortlist and monthly AI budget.
Cash on Delivery only in version 1.
Facebook, Instagram and WhatsApp account setup and access for pilots.
The project name, Plugent.
Every value marked (P), including team roles, schedule and performance targets.
Delivery charge: one flat rate, or different rates by area.
Order status meaning: confirm that a customer-confirmed order starts as Pending until the owner accepts it.
Who pays WhatsApp message and AI costs: each business or Plugent.
### 12.3 Source review notes
Points found while checking the source documents, and how this SRS handles them.

| Finding | Handling in this SRS |
| --- | --- |
| The supplied slide file also contains three slides for a different project (Agentic IELTS Platform, by Jihad Mia). | Excluded. Remove them before sharing the Plugent deck. |
| The proposal says orders are confirmed automatically, but also lists Pending and Confirmed statuses. | The chat confirms receipt; status is Pending until the owner accepts (7.8). |
| "Live in about 10 minutes" depends on Meta approvals and account readiness. | The target excludes approval time (1.4, NFR-03). |
| The proposal does not mention WhatsApp per-message charges. | Added to constraints, risks and budget. |
| Follow-ups are "when permitted", without detail. | Window, template and opt-in guard added (FR-46, 7.9). |
| Booking statuses, lead levels, takeover duration and retention are not defined. | Proposed values are marked (P). |
| "Expanded team management" is later, but staff are mentioned in version 1. | Version 1 has only Owner and Staff roles (FR-43). |

### 12.4 Platform sources checked (5 Dec 2026)
Messenger Platform and IG Messaging API policy
Messenger: Send a Message
Instagram Messaging overview
WhatsApp Business Platform pricing
WhatsApp non-template message pricing update
WhatsApp: Become a Tech Provider
TechCrunch: WhatsApp bars general-purpose chatbots
