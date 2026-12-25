# Plugent on a new PC

Revision 1 · Windows PowerShell · Local offline installation and recovery

This walkthrough used an isolated local clone with fresh settings and volumes on a host with cached Docker dependencies. See the [verification record](AGENTIC_CLEANUP.md). This branch is local. A new PC needs an authorized copy containing these commits. They cannot yet be fetched from the remote.

## 1. Check the host

Install Git, Node.js and Docker Desktop in Linux container mode. On a WSL installation enable virtualization and confirm that the Linux engine starts.

    git --version
    node -v
    docker compose version
    docker info --format '{{.OSType}}'

The tested versions were Git 2.55.0.windows.4, Node v24.15.0 and Compose v5.7.0. The last command must return linux. Docker had about 7.3 GiB of memory. Leave space beyond the 1.7 GB application image for build layers, database and media. Minimum free space was not measured. An empty cache needs access to image and dependency registries.

## 2. Install from the project root

Open the checkout containing PlugentBrain, scripts/local.cjs and ops/local/compose.yaml. Verify the branch is `main` (or a feature branch created from it).

    git branch --show-current
    node scripts/local.cjs start
    node scripts/local.cjs check

Start builds the application and Vite assets, starts PostgreSQL, Redis and Mailpit, prepares the database, installs restricted grants and starts Rails, Sidekiq, the publisher and loopback proxy. Wait for the health check. Open [Plugent](http://localhost:3310) and [Mailpit](http://localhost:3812). No provider key or encoder download is needed. Keyword and spelling search work without the optional text encoder.

The printed private directory under ~/.plugent/&lt;checkout-id&gt;/ depends on the absolute path. Keep local.json private. It holds generated credentials and the integer port settings GATE1_WEB_PORT and GATE1_MAIL_PORT. Defaults are 3310 and 3812 on loopback. Keep both free. Moving a checkout changes its ID. Never replace settings for existing volumes.

## 3. Daily operation

Run status while working. Stop at the end of the session. Resume an unchanged installation later.

    node scripts/local.cjs status
    node scripts/local.cjs stop
    node scripts/local.cjs resume
    node scripts/local.cjs check

Resume starts existing containers without a build or migration. Use start after code, image, port or schema changes, or for missing containers. Resume refuses a worker with a live profile or a legacy publisher without health checks. Preserve the private settings and matching PostgreSQL and storage volumes together. Stop before a volume snapshot. No restore drill was performed. Never reset volumes to fix a login, port or grant error.

## 4. Register fictional shops

1. Complete installation with a unique Platform Admin identity. There is no shared password.
2. Temporarily enable ENABLE_ACCOUNT_SIGNUP in installation settings. The database setting was initially false even with the Compose value set to true. Disabled signup returned 404.
3. Use [signup](http://localhost:3310/app/auth/signup) with a different fictional email for each Owner. Follow the matching confirmation link in Mailpit. Sign in, complete onboarding and disable signup again.
4. Use separate browser profiles. An Owner administers one shop. Check that the other Owner cannot open its catalogue.

Installation, registration, confirmation and access checks used local endpoints. The signup toggle was changed through Rails. The graphical admin workflow was not independently exercised.

## 5. Set up the shop

Choose a blank shop or template in Business setup. Review the business name, profile, language and Friendly or Professional tone. Enable the assistant for Test Chat. Set fulfillment and reviewed delivery fees. Leave unknown fees unset. Review knowledge, policy scope and offer dates before publishing. Catalogue language switches English and বাংলা for the Plugent workspace independently of buyer language.

## 6. Provider boundary

Offline Test Chat requires no API key. To create an empty private template without activating any provider, run

    node scripts/local.cjs live-init

Existing live.json files are preserved. Named provider slots in `scripts/provider-slot.cjs` are `default` (`live.json`), `torve` (`torve.json`), `groq` (`groq.json`), `groq-backup` (`groq-backup.json`) and `tokenharbor` (`tokenharbor.json`). The template fields are baseUrl, model, apiKey, inputUsdPerMillion, outputUsdPerMillion, optional cachedInputUsdPerMillion and dailyBdt. TokenHarbor `:free` models and Torve `laguna-xs-2-1` permit `0` input/output rates. Remove retired replyMode, ragTopK and relaxedReplies properties before using old profiles. Never substitute a different credential.

Only a separately authorized session may mount a selected secret on Sidekiq and allow provider access. Review Platform Admin overrides, model, tool support, HTTPS endpoint, pricing, request limits and cap first. No live activation instructions are certified here. Start recreates the default offline services. A live-to-offline transition was not tested.

## 7. Publish reviewed data

In Catalogue add a product or service. Try a fictional lamp at 950 BDT. Add stock, attributes and variant prices only where known. For CSV review headings, visibility and matched SKUs before confirming. Draft saves and uploads do not publish facts. Mark the item visible and confirm the edit. Open **What can Plugent answer?**, compare draft and published facts and select **Publish reviewed facts**. Refresh until the published column shows the change. Queued requests can expire. Review again if another edit invalidates the request.

## 8. Exercise Test Chat

Send fictional English and Bangla messages. With no provider expect localized fallback and provider_unconfigured. New chat starts a fresh preview. There is no photo input. Never enter customer data.

For scripted checks cover comparisons, mixed language, corrections, delivery fees, shortages, partial baskets, private input, unsupported actions, unrelated questions and instructions hidden in catalogue text. Keep examples outside production prompts. A fallback does not demonstrate conversational quality.

## 9. Read diagnostics

Expand the execution trace. Initial retrieval follows input minimization. Distinguish ranked candidates from current item and variant details. Inspect rounds, tool counts, typed rejections and calculator status separately. Defaults are four rounds and ten calls. A quote verifies supplied rows and quantities. The model may still select incorrect inputs. Rejected lines prevent a final total. Model prose stays unverified. Check elapsed time, input and output tokens, reservations and reported spend separately. Unknown usage retains its debit.

## 10. Developer checks

From the root run the host checks.

    node --check scripts/local.cjs
    node --test scripts/provider-slot.test.cjs tools/agent/universal-scorecard.test.cjs

This accelerated regression command requires the named local development image with installed dependencies and the compiled application image from start. It is specific to the verification host and unavailable on a bare PC without that cache.

    node scripts/local.cjs test --reuse-test-image plugentbrain:pramit-phase1-fixed-dev

The launcher checks dependency compatibility, creates a random PostgreSQL, Redis and Mailpit test project, loads a disposable schema, runs Rails specs, Vitest and the Ruby scorecard and disposes of the test project. Keep tests away from the persistent installation. The uncached test build and separate lint suite are outside this verified list.

## 11. Troubleshooting

- Check Docker Linux mode and subnet conflicts with VPNs or other projects. For port conflicts stop the competing project or choose distinct unprivileged ports in private settings and rebuild.
- For publisher DNS errors check PostgreSQL health and run start to replace legacy containers. The publisher waits for PostgreSQL and retries failures at most three times in succession. Never grant publication to Rails or Sidekiq.
- For missing grants rerun start with matching settings. For stale results check revision, shop and session. Try a new chat instead of flushing shared Redis.
- For Vite heap errors check memory and disk space. Reuse images only with matching lockfiles. Keep shell scripts LF and use a stable Windows checkout path.
- For timeouts, 429 or 503 responses check numeric diagnostics and limits. An eligible 503 retry shares the original deadline. Never share provider bodies, keys or private profiles.
