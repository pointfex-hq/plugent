# Plugent developer setup and Test Chat walkthrough

Use this guide to run `dev-next` on Windows, register a local shop, import a catalogue, test Torve AI and submit a fix. A fresh clone starts with its own database and credentials. Use fictional shop data throughout.

[Sample CSV](../PlugentBrain/public/plugent-demo.csv) · [Torve configuration](#6-configure-torve-ai) · [Troubleshooting](#8-troubleshoot-a-reply) · [Development workflow](#9-make-and-test-a-fix)

## 1. Clone and start Plugent

Install [Git](https://git-scm.com/downloads), [Node.js](https://nodejs.org/) 22 or newer and [Docker Desktop](https://www.docker.com/products/docker-desktop/). Enable WSL 2 and start Docker Desktop in Linux container mode. You need GitHub access to the repository.

Open PowerShell in the folder where you want to keep the project. Run the clone command once.

```powershell
git clone -c http.sslBackend=schannel --branch dev-next https://github.com/pointfex-hq/plugent.git plugent-clean
Set-Location plugent-clean
git status --short --branch
git log -1 --oneline
docker version
docker compose version
node --version
```

Run all remaining commands from the folder containing `scripts/local.cjs`. Docker handles Ruby, frontend dependencies, PostgreSQL, Redis, Sidekiq and Mailpit. The first build downloads dependencies and can take a while.

```powershell
node scripts/local.cjs start
node scripts/local.cjs check
```

Wait for the health check to pass. Keep the checkout in the same folder because its path determines which settings and data volumes the launcher uses.

## 2. Create the Platform Admin and Shop Owner

| Page | Default local URL | Account |
| --- | --- | --- |
| First installation | [Open Plugent](http://localhost:3310) | Create the Platform Admin |
| Platform settings | [Admin sign-in](http://localhost:3310/super_admin/sign_in) | Platform Admin |
| Shop registration | [Owner signup](http://localhost:3310/app/auth/signup) | Create a separate Shop Owner |
| Confirmation inbox | [Mailpit](http://localhost:3812) | Open the local confirmation email |
| Shop dashboard | [Owner sign-in](http://localhost:3310/app/login) | Shop Owner |

1. Open Plugent and finish installation. Choose your Platform Admin email and password.
2. Sign in to Platform Admin. In installation settings, temporarily enable `ENABLE_ACCOUNT_SIGNUP`.
3. In a separate browser profile, open Owner signup. Register a fictional business with a different email, such as `owner@example.test`, and choose a password.
4. Open Mailpit in the Owner browser profile. Find the message addressed to the Owner and follow the confirmation link. If the link opens in the wrong profile, copy it into the Owner window.
5. Sign in to the shop dashboard using the Owner email and password. Return to Platform Admin and disable signup. For isolation testing, register a second fictional shop before disabling signup.

### Where credentials are stored

Save both browser logins in your password manager. Each user chooses their own password. There is no shared login file. For a forgotten Owner password, use the reset link on the sign-in page and check Mailpit.

The launcher prints a **Private settings directory** for this checkout. On Windows it is under `C:\Users\<username>\.plugent\<checkout-id>\`. Open its parent folder with this command.

```powershell
explorer.exe "$env:USERPROFILE\.plugent"
```

| File in that directory | Purpose |
| --- | --- |
| `local.json` | Generated Rails, database and Redis secrets, plus local ports. Keep it with your private backups. |
| `live.json` | Torve API key, endpoint, model, rates and daily cap. Create it in step 6. |

Keep both files outside Git. Each developer creates their own files.

## 3. Set up the shop

Sign in as the Owner and open **Setup**. Save the shop name, language, tone and business instructions. For the examples below, set inside-Dhaka delivery to **৳60** and outside-Dhaka delivery to **৳120**. Leave discounts and special delivery policies off for this test.

Select **Enable the shop assistant**. For live testing, select **Allow model-written replies** and set **Model-written replies in Owner Test Chat** to **Enable in Test Chat**. Save the settings. Use text-only Test Chat.

## 4. Import and map a CSV

Open **Catalogue** and choose CSV import. The [included demo CSV](../PlugentBrain/public/plugent-demo.csv) is inside your clone at `PlugentBrain\public\plugent-demo.csv`. For example, if you cloned into `D:\Projects`, the file is here.

```text
D:\Projects\plugent-clean\PlugentBrain\public\plugent-demo.csv
```

To locate it from the repository root, run:

```powershell
Resolve-Path .\PlugentBrain\public\plugent-demo.csv
```

The included sample contains shirts. To test the assembly follow-up too, save the following as a separate UTF-8 file named `furniture.csv` and import it using the same workflow.

```csv
name,sku,kind,category,price_mode,price_bdt,stock,material,assembly
Cove Stool,CH-501,product,Furniture,fixed,1850,10,Wood,Fully assembled
Oak Chair,CH-502,product,Furniture,fixed,3200,5,Oak,Assembly required
```

1. Upload the file and choose **Map columns**. Check the suggested matches against the table below.
2. For an unfamiliar column, select **Create attribute from this column**. For `assembly`, use the label **Assembly**, type **Text**, and meaning **Whether the buyer needs to assemble the product**. Save and publish the field so buyers can see it.
3. Preview the rows. Check the SKU, price and stock. Select the valid products you want visible and confirm the import. Unselected products stay hidden.

| CSV column | Map to |
| --- | --- |
| `name`, `sku` | Product name and SKU |
| `kind`, `category` | Product type and category |
| `price_mode`, `price_bdt` | Price mode and price in BDT |
| `stock` | Stock quantity |
| `material` | Material, or a published attribute if absent |
| `assembly` | The published Assembly attribute |

## 5. Publish the facts

Open **What can Plugent answer?** in the Owner sidebar. Compare the draft and published columns. Review products, attributes, delivery fees and any shop knowledge. Load additional pages if needed.

Click **Publish reviewed facts**. The request enters a queue. Refresh until the published column shows the expected values. If the shop changed during review, refresh and review again.

Open **Test Chat**, start a new chat and ask `MG-101 er dam koto?`. With the demo CSV the expected price is **৳950**. Expand **What this reply used** to check the source.

## 6. Configure Torve AI

For an authorized live test, agree on a spending cap and use your own Torve key. With the stack running, run:

```powershell
node scripts/local.cjs live-init
```

Open the exact `live.json` path printed by this command in a text editor. Replace the placeholder with your key. The example uses a **৳1 daily cap** and zero rates for a verified free Laguna profile. Confirm your account's actual pricing and use the approved cap before enabling live mode. For paid access, enter the current numeric USD rates per million tokens. You can add `cachedInputUsdPerMillion`, at most the input rate, for prompt tokens the provider reports as cached. Leave it out to charge them at the input rate.

```json
{
  "baseUrl": "https://api.torveai.com/v1",
  "model": "laguna-xs-2-1",
  "apiKey": "REPLACE_WITH_YOUR_OWN_KEY",
  "inputUsdPerMillion": 0,
  "outputUsdPerMillion": 0,
  "dailyBdt": 1
}
```

The adapter appends `/chat/completions`. Save the file, run the following command and refresh the browser. Repeat the command after editing the profile.

```powershell
node scripts/local.cjs live
```

Live mode applies to all shops in this checkout. An active named Platform Admin profile can override the file. Check the provider and model in Test Chat.

## 7. Verify the conversation

Start a **New chat** for each row. Send the messages within a row in order so the assistant has the previous selection.

| Test | Messages | What to check |
| --- | --- | --- |
| Demo shirts | `Compare MG-101 and MG-103` | Black XL costs ৳950 and navy XL costs ৳990. |
| Assembly | `CH-501 er dam koto?` → `Eta assemble korte hobe?` | The stool costs ৳1,850 and comes fully assembled. Check that the follow-up cites Assembly. |
| Different product | `CH-502 ki wood diye banano?` | The answer uses the Oak Chair's material, Oak. |
| Quote and corrections | `Total for 2 CH-501 to Sylhet?` → `Actually make it 3.` → `Change delivery to Mirpur.` | With the example fees, expect ৳3,820, then ৳5,670, then ৳5,610. Verify quantity and delivery separately. |
| Ambiguous area | `Total for 2 CH-501 to Mirpur or Sylhet?` | The assistant should resolve the destination before giving a delivered total. |
| Unknown service | `Can you customize packaging for my wedding?` | Check that the assistant avoids inventing a service or promising contact. |

Inspect **What this reply used** and the execution trace. For a live result, look for a completed model round with `openai_compatible` and `laguna-xs-2-1`. A correct answer marked `offline_verified_answer` came from published data through local recovery. Record it separately from a successful live reply.

## 8. Troubleshoot a reply

```powershell
node scripts/local.cjs status
docker ps --format "{{.Names}}"
```

Find the containers for this checkout ending in `-rails-1` and `-sidekiq-1`. Replace the example names below with the names from Docker. Press Ctrl+C to stop following a log.

```powershell
docker logs --tail 200 -f YOUR_RAILS_CONTAINER
docker logs --tail 200 -f YOUR_SIDEKIQ_CONTAINER
```

| Symptom | Check |
| --- | --- |
| Product missing | Check import visibility, field publication and the published column. |
| HTTP 429 or `provider_rate_limited` | Check Torve quota and wait for the cooldown before retrying. |
| `provider_timeout` | Check the worker trace for the deadline and whether recovery supplied an answer. |
| `invalid_output` | Inspect the rejection reason and repair attempt. |
| `evidence_unavailable` | Check whether the shop published the requested fact. |
| `stale_evidence` | Refresh the published data and retry in a new chat. |
| Port already in use | Stop the stack, edit `GATE1_WEB_PORT` or `GATE1_MAIL_PORT` in `local.json`, run `start` and use the URLs printed by `check`. |

## 9. Make and test a fix

Record the revision, fictional input, expected answer, actual answer, sources and reason code. Remove keys, session tokens and private data from any shared logs. Return to offline mode before development.

```powershell
node scripts/local.cjs offline
git status --short --branch
```

Preserve any existing edits first. From a clean checkout, update the branch and create a feature branch. Replace `your-fix-name` with a short description.

```powershell
git switch dev-next
git pull --ff-only origin dev-next
git switch -c feature/your-fix-name
```

Read [project instructions](../AGENTS.md), [the roadmap](ROADMAP.md), [the system map](SYSTEM.md) and [the matching upgrade step](true-agentic-upgrade-plan-by-orion.md).

| Area | Source |
| --- | --- |
| Test Chat UI and CSV import | [Owner dashboard](../PlugentBrain/app/javascript/dashboard/routes/dashboard/plugent/) |
| Request handling and worker | [Controllers](../PlugentBrain/app/controllers/api/v1/accounts/plugent/) and [jobs](../PlugentBrain/app/jobs/plugent/) |
| AI decisions and evidence | [Orchestrator](../PlugentBrain/app/services/plugent/assistant/agent/orchestrator.rb), [recovery](../PlugentBrain/app/services/plugent/assistant/agent/evidence_recovery.rb) and [reply validation](../PlugentBrain/app/services/plugent/assistant/agent/terminal_plan.rb) |
| Quote calculation | [Buyer constraints](../PlugentBrain/app/services/plugent/assistant/agent/quote_request.rb) and [calculator](../PlugentBrain/app/services/plugent/assistant/tools/calculate_quote.rb) |
| Provider requests | [OpenAI-compatible adapter](../PlugentBrain/app/services/plugent/assistant/openai_compatible.rb) |
| Backend tests | [Rails specs](../PlugentBrain/spec/) |

Reproduce the failure offline and add a regression check. Keep the fix generic across shops. Preserve tenant isolation, approved facts and accepted conversation memory. Rebuild after source changes and repeat the affected scenario.

```powershell
node scripts/local.cjs test
python tools/preflight/test_preflight.py
node scripts/local.cjs start
```

The test launcher uses a disposable project for Rails, frontend and Option B checks. The separate preflight command requires Python 3. At `ed940de`, Rails reported 657 examples, zero failures and six pending. All 94 frontend, 29 scorecard and 14 preflight tests passed. Torve returned HTTP 429 during the assembly check and the cooldown blocked the quote request. Both live checks remained open at that revision.

Review and commit your changes. Stage any new files explicitly by path.

```powershell
git status --short
git add -p
git diff --cached
git diff --cached --check
git commit -m "Describe the behavior you fixed"
git push -u origin HEAD
```

Open a pull request targeting **dev-next**. Include reproduction steps, the fix, test results and any remaining live verification gaps.

## Daily commands

| Task | Command |
| --- | --- |
| First run or rebuild after changes | `node scripts/local.cjs start` |
| Check health | `node scripts/local.cjs check` |
| Disable live calls before stopping | `node scripts/local.cjs offline` |
| Stop and keep the shop data | `node scripts/local.cjs stop` |
| Resume an unchanged installation in its previous mode | `node scripts/local.cjs resume` |
