# Plugent deployment and MVP acceptance guide

> **Deployment checklist. Release approval is pending.** [Current team status](../docs/team/STATUS.md#start-here) · [Remaining Phase 2 plan](phase-2-remaining.md) · [Open issues](../docs/team/OPEN_ISSUES.md)

Use this runbook after the four phases are complete. Run the same customer journey on either hosting route and judge it against the [Plugent Main SRS by Team Pointfex](<Plugent Main SRS by Team Pointfex.md>). The independent Gate 1 run passed and formal Go was recorded at `cbdff1f`. The [team status](../docs/team/STATUS.md) identifies the remaining deployment evidence. See the [Gate 1 decision](gate-1/GO-NO-GO.md). Oracle ARM64, live channels, Gemini and the complete orders workflow require their own release evidence.

| Route | Use | Public entry point |
| --- | --- | --- |
| Oracle Cloud Always Free Ampere A1 | Shared staging and longer demos | HTTPS reverse proxy or named tunnel to Rails |
| Local PC with Docker Compose | Supervised demos and development | HTTPS tunnel to the Meta callback paths. Team dashboard stays on localhost. |

## First briefing for teammates and their AI agents

Use the checklist below during development. Use the release walkthrough after the four phases. On first inspection, read the [team workflow](team-workflow.md) and [Gate 1 decision](gate-1/GO-NO-GO.md), then tell the teammate in plain language:

1. The recorded gate and phase, their next task and the first dependency they need for it.
2. Which deployment mode the evidence covers. An **offline PC** can rehearse local catalogue, inbox records, orders and bookings with synthetic data once the software is installed. A **connected PC** can use Gemini and receive real messages while the PC and tunnel are online. An **online server** keeps serving shops when the developer closes their laptop.
3. For each dependency due now, name its owner, how to obtain it and the check that proves it works. Report **verified**, **missing** or **unverified** using dated evidence for that environment. A row in this guide is a requirement, not proof that an account, secret or approval exists.
4. Report Messenger, Instagram and WhatsApp separately. Give the next human action, such as accepting a tester invitation. Ask for confirmation that a secret was installed privately; keep its value out of chat, logs and Git.

## Dependency checklist by first phase of use

| First needed | What to get and who gets it | Local PC | Online deployment and proof |
| --- | --- | --- | --- |
| Phase 1 · application and host | Pointfex chooses the host. Use Docker with Compose to run Rails, the Vue dashboard and the Sidekiq background worker from the team build. For Oracle, open a team-controlled cloud account and check home-region capacity and Always Free eligibility before provisioning. | Check Linux Docker, available RAM, disk and ports. Keep live-channel testing in a separate project from Gate 1. | Follow Route A below. Verify the server architecture, deployed image, login, worker delivery and restart. Choose paid capacity if the free host cannot meet the pilot's availability or recovery needs. |
| Phase 1 · database and job queue | Codex configures PostgreSQL with pgvector (catalogue similarity search) and Redis (queued work). The single-host setup supplies both through Compose; a separate hosted database subscription is optional. | Keep data on persistent private volumes. Create a product, restart, and check it is still there. | Use separate migration and restricted app credentials. Prove shop isolation, restart the worker and complete a queued job. |
| Phase 1 · files and recovery | Codex sets up private persistent storage shared by web and worker. Pointfex chooses a separate backup destination, such as a private object-storage bucket, and checks its quota and cost. | Use synthetic private photos. Check that another shop cannot open a copied image link. | Back up files and database off the server. Restore both together and verify an order and its media. |
| Phase 1 · domain and mail | Pointfex controls a domain and an email sender. For real mail, register with a transactional email provider, verify the sender domain using the provider's DNS records, and install its SMTP delivery credentials privately. | Mailpit catches confirmation/reset email locally. A fully offline rehearsal needs no public domain. | Point an app hostname at the HTTPS service. Confirm signup and reset using a real external mailbox. Check domain renewal and mail-provider costs. |
| Phase 1 · test shops; Phase 4 · pilot owners | Pointfex prepares a fictional clothing shop and repair business with Bangla product sheets, prices, stock, photos, hours and policies. Recruit two real businesses and obtain permission before importing their data. | Use the fictional shops for setup, photo, isolation, order and booking tests. | Each pilot owner approves their own data, channel access, delivery fees, booking rules and receipt details, then checks a completed customer journey. |
| Phase 1 preparation; Phase 3 live tests · Meta | Pointfex sets up a Business Portfolio and developer app for the test environment, adds testers and prepares business verification details, privacy policy, data deletion instructions and review demos. Use a separate production app and record approvals per channel. | Offline uses fixtures. For real messages, register a stable HTTPS callback through a named tunnel and keep the PC awake. | Register the production callback and required sign-in return addresses. Verify signed incoming messages, manual replies and channel-specific permissions before client onboarding. See the three assets below. |
| Phase 2 · Gemini | Pointfex creates a team Google project and a Gemini API key in Google AI Studio. Use separate test and production credentials. Review the selected model's quotas, data terms and budget before sending client content. | Offline uses prepared answers for rehearsals. A live Gemini test needs internet. Start with fictional data on an eligible free-tier model. | Keep the key on the server. Demonstrate a grounded reply, an unknown product and safe behavior when quota runs out. [Get a key](https://ai.google.dev/gemini-api/docs/api-key) · [Pricing](https://ai.google.dev/gemini-api/docs/pricing) |
| Phase 3 · public access for callbacks | For the connected PC, Pointfex adds a domain it controls to Cloudflare and creates a named tunnel. Codex forwards the required callback paths to Plugent. | From another network, verify the callback works and unrelated paths are rejected. Keep Mailpit, database and Redis private. | Use a stable HTTPS hostname. Verify any required login redirects and test actual photo and receipt delivery through the channel's supported upload or authorized media mechanism. [Tunnel setup](https://developers.cloudflare.com/tunnel/get-started/) |

### Which three Meta accounts does a shop need?

**Pointfex owns the integration app. Each shop owns and authorizes the business assets for the channels it wants. A customer uses whichever channel they already use.** Start with Messenger. A shop can connect one channel; the full Plugent release needs separate evidence for all three. Each shop can share the same Plugent installation while its records and authorizations remain isolated.

| Channel | What the shop gets and how | First proof |
| --- | --- | --- |
| Messenger | Create a **Facebook Page** for the shop or use its existing Page. A person with Page messaging permissions signs in and selects the Page for Plugent. The Page receives customer messages. | An authorized tester messages the Page from their phone and receives a manual reply from Plugent. [Messenger setup](https://developers.facebook.com/docs/messenger-platform/getting-started/quick-start/) |
| Instagram | Switch the shop's Instagram profile to a **professional account**; Business is the suggested type. The [fork default](../PlugentBrain/config/installation_config.yml) uses Instagram Login, which can authorize it directly. If the deployed configuration uses Facebook Login instead, link the professional account to a Facebook Page first. | Send an Instagram DM from a tester, reply in Plugent and check the same Instagram thread. [Instagram Login](https://developers.facebook.com/docs/instagram-platform/instagram-api-with-instagram-login/) |
| WhatsApp | In the app's WhatsApp setup, use Meta's **test business number** and add a permitted test recipient. For the pilot, the shop authorizes its **WhatsApp Business Account** and registers a business-controlled number that can receive the verification code. Check eligibility for migration or continued mobile-app use before changing an existing shop number. | Exchange messages in both directions with the test number. Repeat on the authorized pilot number and check messaging rules and charges for the intended use. [Cloud API setup](https://developers.facebook.com/docs/whatsapp/cloud-api/get-started) · [Pricing](https://business.whatsapp.com/products/platform-pricing) |

Record the environment, channel, shop, tester role, date, inbound result, manual reply, AI reply and media result. Record public-access approval separately from successful tester access.

## Common release setup

1. Record the release commit, completed phase gates, reviewer, and target architecture. Build the team-owned image from `PlugentBrain`. Rails and Sidekiq use the same image. Rails serves the Vue dashboard.
2. Prepare a release Compose manifest and private environment file. Review the upstream-derived `PlugentBrain/docker-compose.production.yaml` before use. Replace upstream app image references and verify the release-specific migration command, environment keys, callback routes, and health checks. The [Gate 1 setup](gate-1/README.md) remains the isolated baseline. Use a separate project and volumes for channel testing.
3. Plan the services and permissions:

   | Service | Deployment requirement |
   | --- | --- |
   | Rails and Sidekiq | Same image digest, native Account membership, private runtime database and Redis connections, server-side secrets. Verify web readiness and real worker execution separately. |
   | PostgreSQL | Compatible pinned image and persistent volume. Run schema changes under a migration role. Use a restricted app role and verify RLS on new tenant tables. |
   | Redis | Private authenticated endpoint and persistence suitable for the worker queue. Verify recovery after restart. |
   | Media and email | Private persistent media accessible to web and worker with authorized or expiring links. Use internal Mailpit for rehearsal and approved SMTP for a pilot. |
   | External provider access | Separate Meta app, test assets and Gemini key for each environment. Allow outbound access needed by the enabled providers. Keep credentials and customer data out of logs and source control. |

4. Before accepting real orders, back up the database and private files off the host. Restore them in a separate environment and verify order counts, amounts, media permissions and recovery time.

## Route A · Oracle Cloud Always Free

1. Provision an **Ampere A1 Flex ARM64** VM in the tenancy home region. Oracle currently lists an Always Free allowance equivalent to 2 OCPUs and 12 GB of RAM and 200 GB of block storage per tenancy. Check the Console for eligibility and remaining allowance before provisioning. Capacity can be unavailable and idle free instances may be reclaimed. Keep the local route available. [Oracle Always Free resources](https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm)
2. Choose a supported ARM64 Linux image. Set up SSH key access restricted to trusted administrators. Install Docker Engine and Compose. Check `uname -m`, `docker version`, `docker compose version` and `df -h`. Allocate persistent disk space for PostgreSQL, Redis and media. Expose HTTPS through the proxy or tunnel and keep application internals private.
3. Check that every base and dependency image supports ARM64. The existing Gate 1 evidence is for amd64. Build on ARM64 or use an ARM64 CI builder, then record the image ID and registry digest when applicable. Example from the repository root:

   ```sh
   revision=$(git rev-parse HEAD)
   docker build --platform linux/arm64 \
     --build-arg "PLUGENT_REVISION=$revision" \
     -f PlugentBrain/docker/Dockerfile \
     -t "plugentbrain:$revision" PlugentBrain
   docker image inspect "plugentbrain:$revision" --format '{{.Id}} {{.Os}}/{{.Architecture}}'
   ```

4. Save the release manifest and private environment on the VM. Validate them with `docker compose config --quiet`. Start PostgreSQL and Redis, run the one-shot migration with migration credentials, then start Rails and Sidekiq with runtime credentials. Check `docker compose ps`, the application health response, browser sign-in, and a real worker job. Repeat readiness after a controlled restart.
5. Configure a stable HTTPS hostname. Restrict the staging dashboard to the team. Allow the approved webhook callback paths to reach Rails and validate signatures there. Confirm the public URL works from outside the VM. Test backup, restart and rollback before attempting the shared client scenario.

## Route B · Local PC with a public HTTPS tunnel

1. Use the [Gate 1 preflight](gate-1/README.md) to check Docker, memory, disk and ports. Start a separate Compose project with fresh volumes on the PC. Build the same release for its architecture, apply migrations and start Rails and Sidekiq. Check the dashboard on localhost and confirm local job processing.
2. Set up a named HTTPS tunnel when possible. Point it to a local reverse proxy whose allowlist forwards only the release's enabled Meta callback paths. Allow the provider verification GET and delivery POST. Preserve the raw request body and signature headers. Return 404 for other public paths. Keep the dashboard, Mailpit, PostgreSQL and Redis local. Verify from a second network that the public endpoint rejects unrelated paths. [Cloudflare Tunnel setup](https://developers.cloudflare.com/tunnel/get-started/)
3. Allow Rails and Sidekiq to call the approved Meta and Gemini endpoints. Configure the release's Gemini adapter with a development key on the server. Use a model available under your test quota and synthetic catalogue data, messages and photos on the free tier. Review provider terms before sending any client data. [Gemini API pricing and data use](https://ai.google.dev/gemini-api/docs/pricing)
4. Keep the PC, Docker, worker and tunnel running throughout the demo. If the callback URL changes, update and verify it in Meta before testing again. Test recovery from a controlled interruption and record delayed, dropped or duplicate events.

## Channel setup for either route

1. Start with a dedicated Facebook test Page and a team-owned Meta development app. Add the phone user's real Facebook account as an app tester and confirm the role is accepted. Store the app secret, Page token and webhook verify token server-side.
2. Register the environment's HTTPS callback, complete the verification challenge and subscribe the Page to the required message events. Send a real message from Messenger on the tester's phone. Watch it appear in Plugent's inbox and send a manual reply to the same conversation before enabling Gemini. [Meta Messenger quick start](https://developers.facebook.com/docs/messenger-platform/getting-started/quick-start/) · [Meta webhook setup](https://developers.facebook.com/docs/graph-api/webhooks/getting-started/)
3. Repeat for the Instagram professional account and the WhatsApp Business test setup. Record inbound, outbound and media capabilities per channel. A real phone message from an authorized tester proves the integration path. Onboard ordinary client accounts only after the required public access approvals, channel permissions and pricing checks are complete. [Meta Instagram Messaging API](https://www.postman.com/meta/instagram/documentation/6yqw8pt/instagram-api)

## Same customer scenario on both routes

Use two synthetic tenants: a clothing shop and a repair business. Run the same fixtures on both hosts with separately configured test assets.

1. **Setup.** The clothing Owner creates the business, selects a template, imports a Bangla CSV catalogue and sets a delivery fee. Verify the Staff role and check that the repair Owner cannot access the clothing catalogue or private images. Run dashboard Test Chat and toggle the assistant off and on.
2. **Real inbox and AI.** From Messenger on a phone, the tester asks “Black shirt M size ache? Price koto?” Verify the reply in the original thread against the catalogue. Repeat in Bangla and English and on the other enabled channels. Test a product code, known photo, unrelated photo, verified suggestion, quota limit and missing data fallback.
3. **Human takeover.** Exercise each FR-39 trigger in a separate conversation: complaint, refund request, uncertain answer and request for a person. Check that each pauses the AI and alerts staff. Staff replies from Plugent. Verify AI silence during the takeover, timed return, indefinite takeover and explicit resume. A stale timer or queued AI response must respect the newest state.
4. **COD order.** Ask for one shirt and check quote, amount, fee and total. Verify that leaving the quote unconfirmed creates no order. Confirm explicitly and verify a single Pending order, correct stock and a receipt in the original thread. Retry the confirmation and exercise a last-unit race. Verify Owner acceptance to Confirmed and test shipping, delivery and an eligible cancellation with separate fixtures.
5. **Booking.** Book a repair slot in the second tenant. Confirm once, check the receipt, and test duplicate confirmation and a competing reservation. Verify order, booking and media visibility stays within the correct business.
6. **Optional follow-up.** If enabled, prove opt-out, stop on purchase or booking, allowed templates, window checks, and logged decisions. Verify analytics against a known fixture if it ships.

## MVP checks against the Main SRS

Record **Pass**, **Fail**, **Not run** or **Not applicable**, with a reason, for each hosting route. One Messenger test does not establish three-channel readiness.

| SRS acceptance | Evidence |
| --- | --- |
| AC-01 | Setup, catalogue import, connection, Test Chat and go-live controls. Record NFR-03 setup time with prepared data. |
| AC-02 | Grounded Bangla, English and Banglish replies on all release channels, missing-data behavior and NFR-01/04 measurements. |
| AC-03 | Guided discovery, product code, catalogue photo match and no-match cases. |
| AC-04 | Available catalogue suggestions, usage limits and cost logging. Generated virtual try-on is out of scope. |
| AC-05 | Explicit order and booking confirmation, replay and concurrency checks, exact totals and receipts. |
| AC-06 | Order statuses, inbox, catalogue and applicable history, with Owner and Staff behavior. |
| AC-07 | Waiting alerts, staff-only control during takeover, timed return and explicit resume. |
| AC-08 | Analytics and follow-up evidence for the functions enabled. |
| AC-09 | Cross-tenant denial, restricted DB roles, verified webhooks, private files and safe AI tools. |
| AC-10 | Record applicable NFR evidence, including capacity, compatibility, uptime, restore and build/test results. Check the defect register for zero open Blocker or High defects. Measure uptime over the SRS reporting period. |
| AC-11 | Two different businesses complete the pilot journey and required Meta approvals are recorded. |

For each run capture reviewer, time, host, commit, image ID/digest and platform, channel, SRS ID, expected and actual behavior, safe status/event identifiers, issue owner and verdict. Keep tokens, login details, customer data and confirmation URLs out of shared evidence.

## Failures and recovery

| Symptom | Action |
| --- | --- |
| Meta challenge or delivery fails | Check public HTTPS, exact path, verify token, subscription and app roles. Confirm proxy forwarding and Rails signature verification. |
| Message arrives but AI stays silent | Check tenant AI switch, takeover state, Sidekiq and Redis, provider credentials and quota. Verify the manual reply path. |
| Duplicate reply or order | Pause automation on the affected test tenant. Check event IDs and confirmation idempotency, then rerun the retry and concurrency cases. |
| Host or tunnel unavailable | Restore the recorded image and configuration or use the other route. Recheck the channel callback and run the manual round trip before resuming. |
| Release fails after migration | Pause automation, check migration compatibility and use the approved rollback procedure. Restore to an isolated environment if needed, then reconcile orders before reopening the pilot. |

Use free hosting for staging while it meets the checks above. Accept a live client pilot only after the SRS evidence, public channel approvals, recovery rehearsal and pilot sign-off are recorded.
