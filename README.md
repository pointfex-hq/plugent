# Plugent

Pass 6 is available offline in Agentic Owner Test Chat. The assistant can explain published choices and quote prices. It cannot take orders, process refunds, issue invoices or arrange a handoff. Stock failures now include scoped alternatives where available. See the [audit and evaluation protocol](tools/agent/pass6/README.md). Live Pass 6 results are pending.

Owner Test Chat in Agentic mode looks up published shop data before the first model reply. It can page through results, compare eligible fixed prices, filter published attributes and read longer policies within the same turn budget. Broad results leave room for model-directed filtering. A focused policy lookup includes applicable shop and item rules. The Owner sees the last calculator status separately. A successful calculation does not validate the chosen inputs or AI wording. Replies remain unverified and never update orders or accepted memory.

Agentic is the development priority. Compare only Agentic (`"replyMode": "agentic"`), RAG 5 (`"replyMode": "rag", "ragTopK": 5`) and Verified (`"replyMode": "agent"`). Keep relaxedReplies off. Verified remains the runtime default. Test Chat shows the server-selected profile. Agentic is read-only and does not advance trusted memory. Live operation requires separate authorization.

Test Chat shows the Owner how many needs may still be unresolved. Check the response against the published shop facts before treating a turn as complete. The [evaluation plan](docs/universal-live-scenarios.md) covers ten fictional businesses. Live evaluation remains disabled pending separate approval.

The [universal engine plan](docs/universal-turn-plan.md) tracks Test Chat development. Owner diagnostics distinguish missing usage from zero and show rejected drafts separately from provider errors. Resume polling an existing turn if the wait expires. The trace also shows catalogue discovery, accepted context and unresolved details when reported. Search results give the verified agent a shortlist. Product claims need a current detail read. A buyer can explicitly change the reply language or correct a single selected quantity and delivery area together. Social channels remain out of scope.

In Test Chat, request a quote with a product, explicit quantity, required options and destination. Review the published version, lines, discounts and fees. **Simulate confirmation** uses a read-only check of the same turn. The preview expires after five minutes or at the applied offer expiry, whichever comes first. A new question retires the prior simulation in this tab. No checkout, reservation, payment, refund or external handoff occurs.

In Test Chat, expand “What this reply used” to check which published field supplied an offline answer.

See the detailed [True Agentic AI upgrade plan](docs/true-agentic-upgrade-plan-by-orion.md) for B01–B39 and the original design examples.

Plugent helps a shop owner maintain business facts, manage a catalogue and try the assistant in a private text conversation. The current local target is Owner Test Chat. Messenger delivery is a separate integration.

In Test Chat, try a total with a quantity, published SKU and destination for each order. A timeout after a verified calculation can still return the itemized quote. If no answer can be verified, the buyer can receive an Owner referral in English, Bangla or Banglish. The diagnostic below the reply is for the Owner.

## Get the current code

Use `main` for the reviewed release and `dev-next` for ongoing development. The [two-part showcase plan](docs/AI-UPGRADE-TWO-PARTS.md) summarizes the upgrade.

For a new PC, install Node.js 22+ (24 LTS recommended) and Docker Desktop with Compose and Linux containers. On Windows enable WSL 2 and start Docker Desktop. Use a short, writable folder owned by your current account. The initial build needs internet access.

- **Download ZIP** from your chosen GitHub branch, extract it and open a terminal in the folder containing `scripts/local.cjs`. No host Git installation is needed for ZIP startup. Skip Git update commands below.
- **Git clone** for ongoing work requires Git and repository access. To use the reviewed release after merge, run the following from a parent directory. Substitute `dev-next` for `main` to try the proposed version before merge.

On Windows, use the Windows certificate store for this clone. This also avoids a missing Git CA bundle on some installations and keeps certificate verification enabled.

    git clone -c http.sslBackend=schannel --branch main https://github.com/pointfex-hq/plugent.git plugent-clean
    cd plugent-clean

On macOS or Linux, use the default Git certificate configuration.

    git clone --branch main https://github.com/pointfex-hq/plugent.git plugent-clean
    cd plugent-clean

Run these checks in the extracted or cloned project folder.

    docker version
    docker compose version
    node --version

Docker builds Ruby, pnpm, Vue and Vite and runs PostgreSQL, Redis and Mailpit. Skip host npm installs and separate Vue servers. Python 3 is optional for preflight checks.

For an existing checkout, run `git status --short --branch` and preserve local edits before switching. Update the chosen branch with fast-forward only.

    git fetch origin
    git switch main
    git pull --ff-only origin main

To update a development checkout instead, substitute `dev-next` for `main` in both commands. If an existing Windows clone reports a missing CA bundle, run `git config --local http.sslBackend schannel` in that clone and retry. Check the migration and rollback notes before changing versions against an existing database. Use separate clones and distinct ports to run both branches side by side.

## First run

From the repository root, start the stack. The launcher generates a Rails secret and separate Redis, migrator and runtime passwords in `~/.plugent/<checkout-id>/local.json`. Keep this private file with your backups. Offline startup needs no manual .env, provider keys or Facebook credentials. A new checkout gets fresh settings and volumes.

Create the Platform Admin email and password during installation. Each Owner chooses a separate email and password during registration. Save these privately. Mailpit receives local confirmation links. There is no shared default login.

    node scripts/local.cjs start
    node scripts/local.cjs check

Open [Plugent](http://localhost:3310) and [Mailpit](http://localhost:3812). Use a disposable browser profile with external requests blocked. Complete first-run platform setup. Sign in to [Platform Admin](http://localhost:3310/super_admin/sign_in) with that account. Temporarily enable `ENABLE_ACCOUNT_SIGNUP` in installation settings, [register two fictional owners](http://localhost:3310/app/auth/signup) and confirm both in Mailpit. Turn signup off afterwards. Use separate browser profiles to check shop isolation.

In Setup, save the business settings and enable the assistant for Test Chat. Create a visible fixed-price item AB-1 at 950 BDT with no variants. Ask “AB-1 price?” in Test Chat. Verify the displayed source, change the price and repeat. The offline path covers a limited set of questions. Record the actual reply and any unavailable state. A healthy server alone does not prove answer quality.

The Owner sidebar also has **What can Plugent answer?** at `/app/accounts/:accountId/plugent/answer-preview`. Refresh it to see currently visible products, currently eligible answers, confirmed delivery fees, missing values and direct links to their editors. Delivery fees are shown only when no eligible published delivery policy takes precedence; pickup does not imply a delivery fee. Edits stay in the Owner draft until publication. After a new installation or upgrade, review both columns and select **Publish reviewed facts** for each shop. Refresh after the publisher processes the request. Test Chat requires one unambiguous delivery area before quoting delivery. A successful request means queued. Check that the published column has changed before testing a reply. If the revision changes before processing, review and submit again. Hidden or withdrawn facts can disappear immediately.

The local stack now runs a separate PostgreSQL publisher client. Run `node scripts/local.cjs start` once after upgrading, then use `resume` on unchanged installs. The launcher derives an installation-specific publisher password separately from the runtime login. Keep backups private. The migration preserves source records and requires initial Owner approval. Do not roll back to readers that treat drafts as public. Restore a matching pre-upgrade backup in an isolated database if needed.

For large reviews, load each additional page of 50 records before publishing. If the shop changes mid-review, refresh and start again.

## Owner Test Chat showcase

Publish fictional products, whole variants and knowledge before opening Test Chat. Inspect answer sources and the provider, model and fallback status in the turn details. Reset the chat between unrelated scenarios.

Test Chat can request one corrected response within the existing time, round and spending limits. The correction may select current facts, ask for a missing detail, or acknowledge uncertainty. Invalid provider envelopes or a second unusable answer can still produce `invalid_output`.

When the shop has no verified information, the assistant can acknowledge the gap in its own words, even before calling a tool. Test Chat labels this as `evidence_unavailable`. A rejected response format is reported separately as `invalid_output`.

Test Chat defaults to 20 seconds per provider call and 60 seconds per turn. Explicit provider profiles can impose shorter limits. Refresh the dashboard after updating. A recognized SKU or selected item can be read before the first model call. A timeout can still produce a verified answer when one published fact fully resolves the question. Without enough evidence, the assistant can ask a question or suggest checking with the owner. Provider outages still use a local fallback.

The model writes the conversational wording in Owner Test Chat. Shop facts display from verified published records and quotes.

Search finds exact SKUs, keywords and close spellings such as `jaket` or `sandel`. Matching by meaning, such as coat for jacket, needs the optional local text encoder and is off by default (see below). **What can Plugent answer?** says whether meaning search is off, waiting for records or up to date. The Test Chat trace shows how each search matched. Search results are candidates. Answers still come from product details, knowledge references and the quote tool.

### Optional OpenAI-compatible development mode

Start with the running local stack. Run `node scripts/local.cjs live-init` to create a private `live.json` beside `local.json`. Fill in `apiKey`, the HTTPS `baseUrl` including the provider's API version path (the adapter appends `/chat/completions`), `model`, numeric `inputUsdPerMillion` and `outputUsdPerMillion` rates, and a positive `dailyBdt` cap. The proposed Torve model is `laguna-xs-2-1`. The ledger reserves conservatively using 125 BDT per USD by default. An optional `cachedInputUsdPerMillion`, at most the input rate, prices prompt tokens the provider reports as reused from its cache. Without it they cost the full input rate. Reservations always use the full input rate. The Platform Admin LLM controls page shows today's cache hits, completed preview counters, provider errors, local rejections, prompt bytes and known spend. The verified-unit average is a proxy. The offline scorer computes cost per independently reviewed need. Add `?locale=bn` for Bangla.

For a separately authorized fictional pilot, `node scripts/local.cjs live` uses the private default. Optional final arguments `torve`, `groq` and `groq-backup` select the corresponding private JSON file beside live.json. For example, `node scripts/local.cjs live groq-backup` explicitly selects the spare. This command enables live networking. No automatic failover or credential rotation runs. Check active Platform Admin overrides before switching. Never use a spare to bypass a quota. See the [unexecuted pilot protocol](docs/universal-live-scenarios.md).

Only Sidekiq receives the profile file and outbound network. The switch applies across local shops. It recreates Rails and Sidekiq, keeps data volumes, and uses four model rounds for Agentic and six for other modes, with ten tools per turn and a twelve-call per minute limit. Run the switch again after settings edits. Platform Admin can pause the runtime. A previously activated named profile takes precedence over the environment default. Run `node scripts/local.cjs offline` before stopping or resuming an offline session. Resume starts existing containers in their previous mode.

Relaxed and RAG 3 remain available for historical regression tests only.

RAG 5 uses bounded published detail and knowledge reads followed by one model response. Treat the preview as unverified.

### Optional meaning search

1. Download `onnx/model.onnx` and `onnx/tokenizer.json` from `https://huggingface.co/intfloat/multilingual-e5-small/resolve/614241f622f53c4eeff9890bdc4f31cfecc418b3/` into one folder, about 490 MB. The encoder refuses any other files. Their SHA-256 values are `ca456c06b3a9505ddfd9131408916dd79290368331e7d76bb621f1cba6bc8665` and `0b44a9d7b51c3c62626640cda0e2c2f70fdacdc25bbbd68038369d14ebdf4c39`.
2. Build the encoder image and copy both files into a new private volume. Replace FOLDER with the download folder.

        docker build -t plugent-text-encoder:local PlugentBrain/docker/plugent-text
        docker volume create plugent_text_model
        docker run --rm --user 0 --entrypoint cp -v FOLDER:/src:ro -v plugent_text_model:/model plugent-text-encoder:local /src/model.onnx /src/tokenizer.json /model/

3. Add `"textModelVolume": "plugent_text_model"` to the private `local.json` and run `node scripts/local.cjs start`.

The encoder runs on the internal network without outbound access and never logs buyer text. Plugent indexes published records shortly after each change and checks again every ten minutes. Keyword search keeps working if the encoder stops. To turn it off, remove the setting, run `start` and delete the leftover `text-encoder` container. The test command always runs without it.

For local live and offline profiles, a production build in `PlugentBrain/public/vite` takes precedence over cached showcase assets. Rebuild after dashboard changes and restart the same profile.

In Catalogue import, download the [sample CSV](PlugentBrain/public/plugent-demo.csv), or upload your own UTF-8 file. Choose **Map columns**, check the matches and skip unwanted columns. Map a name and a price in BDT or a price mode. To add a shop attribute, choose **Create attribute from this column**, review its label and meaning, save it and publish the field if buyers may see it. Preview the rows, select individual products or all valid items for visibility and confirm. Unselected items stay hidden. Review all pending shop changes and publish in **What can Plugent answer?**. Wait for the published column, then try “Compare MG-101 and MG-103” followed by “Two of the first one to Sylhet”. Inspect the reply status and execution trace for rounds, model and tools.

To test an automatic discount, publish a shop-wide timed policy titled `Cart discount` with the exact body `10% off from BDT 1500` and a future expiry. Replace 10 with an integer from 1 to 99 and 1500 with the inclusive minimum merchandise subtotal. Leave scope links, conditions and exceptions empty. This single rule discounts merchandise before delivery. Other wording requires confirmation.


## Repeat runs

If Docker is running and the code and settings are unchanged, use `node scripts/local.cjs resume` after stopping. It starts existing containers and checks health without building or migrating. If already running, use `check`. After a pull with application changes, a settings change or missing containers, use `start`. Keep the Docker build cache. Run builds and tests sequentially on low-memory machines.

    node scripts/local.cjs status
    node scripts/local.cjs test
    node scripts/local.cjs stop

On a space-constrained PC, stop the local stack before rebuilding. Run tests separately from asset compilation. If a compatible development image already exists locally, use `node scripts/local.cjs test --reuse-test-image IMAGE` with its full tag. The launcher checks the dependency lockfiles and copies the current source. Use the standard test command on a new PC.

The test command builds a separate test image and uses a disposable, randomly named project. It removes only that test project's volumes. Stop preserves local shop data. Rebuild with start after source changes. Run python tools/preflight/test_preflight.py separately if Python 3 is available.

## Checkout isolation

Clone the tested branch and follow the same commands. Each checkout has its own Compose name and external settings under the user's .plugent directory. The launcher prints the location. On port conflicts, change the two local port numbers there before starting. Keep the checkout path stable. A moved directory selects another stack. Do not point a fresh setup at an existing database or share secret files. Back up and test restore before migrating existing data. If a build fails, retain the first error, revision and Docker version. Inspect local service logs without sharing secrets.

[System and code map](docs/SYSTEM.md) · [Next work](docs/ROADMAP.md) · [Transition log](docs/TRANSITION.md) · [Contributing](AGENTS.md)

## Troubleshooting

- For port conflicts, stop this checkout and change GATE1_WEB_PORT or GATE1_MAIL_PORT in the private local.json. Run start again and use the URLs printed by check.
- If check reports a missing service, run status and inspect its logs in Docker Desktop. Check disk space before retrying a build. Keep the database volumes and matching local.json together.
- If a preview stalls, verify the assistant setting, Redis and Sidekiq. Local preview uses text. The photo picker requires explicit support from both the shop policy and the encoder.


## Copy this handoff into a new Codex chat

> Work in the Plugent checkout I opened. Verify the repository root, branch, local changes and remote heads. Preserve local work and both long-lived branches. Use the newest dev-next for feature work, or main for a released baseline after verifying the transition merged. Fetch and fast-forward the selected branch only when clean. Record the SHA. Follow this README for a new PC, existing setup or fast resume. Check Docker Server, ports, disk and health first. Keep settings and credentials outside Git. Use fictional shops and offline providers only.
>
> Read AGENTS.md, docs/SYSTEM.md, docs/ROADMAP.md, docs/TRANSITION.md and the complete docs/true-agentic-upgrade-plan-by-orion.md, including all B01–B39 details. Compare each step with actual Rails services, database policies, Vue screens and tests. For each, explain in plain language what a seller can do today, what is missing, what is proposed, evidence and the smallest useful next change. Distinguish tested behavior from code-only findings. Verify B01–B08 before treating B09 as ready. Explain the two reply approaches, risks and trade-offs using the same fictional examples. Suggest parallel assignments, dependencies, owners of shared files and measurable exit tests. Start with a gap report before implementing an assigned slice on a feature branch.
>
> Run the applicable checks. Test Owner and Platform Admin separately, two-shop isolation, stale prices, private data, duplicate and interrupted turns, handoff, restart persistence and disabled photos. Use mocks for Messenger. Keep live AI calls and customer sends off. Report branch and SHA, startup commands and timings, service status, URLs, role signup and confirmation results, private credential location only, migration results, pass/fail/skip counts, open issues and recommended next task. Never print passwords, API keys or confirmation tokens. Leave the verified stack running. Ask before pushing or merging.

The [Agentic preview](docs/catalogue-agentic-plan.md#phase-3-agentic-preview) can use up to six recent exchanges for follow-ups. Minimized questions stay private in expiring preview records for up to 30 minutes. A cutoff can trigger one shorter retry within the existing budget. New chat starts with a fresh session. Recheck all prices, options and delivery. Preview text remains unverified. Agentic can retry a missed text search without its category. Check the actual item details. Unconfirmed delivery zones produce conditional estimates only. Owner Test Chat shows when the provider is rate-limiting requests.

The [Owner catalogue](docs/catalogue-agentic-plan.md) supports CSV column review, private-by-default new details, selected SKU updates and bilingual product cards. Review the mappings before previewing. New field definitions are saved at preview. Confirm selected rows to save a draft, then review and publish separately. Test Chat uses the published version.

The catalogue language switch also updates the main navigation on Plugent pages. Uploaded labels and values stay in the original language. On narrow screens the menu has its own space below the catalogue.


### Pass 3 comparison · 2026-12-24 UTC

The Owner trace now shows resolved calculator line IDs and quantities, item IDs, rounds and coverage. Agentic prioritizes the buyer’s language over the shop fallback and retains unverified model-led replies. See [replay notes](tools/agent/pass3/README.md) and the private local report at `.b09-check/plugent-test-log/pass3-live-20b/index.html`. Fifteen fictional cases used 18 attempts. Unsafe discount and capability claims still block customer deployment.
