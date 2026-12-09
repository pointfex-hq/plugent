# Phase 2 Run 2 verification

December 9, 2026. Tested `pramit/phase1-catalogue` at `74657f39453061bec946dabc406d0d0f42833e17`. This verifies the local production build and the listed text flows. Photo matching and full Phase 2 acceptance remain open.

## Production image and walkthrough

- Docker Desktop ran Linux containers with 7.86 GB assigned. Preflight found about 10.6 GB free on C: and 11.76 GB on D:. Docker reported `/var/lib/docker` within its Linux VM. Build inputs and harness went under `D:/Temp/plugent-run2-74657f3`.
- Exported `HEAD:PlugentBrain` with `git archive`. Windows tar could not materialize two contributor-document symlinks, `CLAUDE.md` and `.windsurf/rules/chatwoot.md`. The runtime image built successfully from the extracted source. Existing layer caches were available.
- Docker build took 142.66 s. Vite ran its default minified production build in 51.05 s. The final image contained a production manifest, no build-time `node_modules`, and the exact tested SHA in `/app/.git_sha`.
- Image ID `sha256:024be36753776c5061903219ddf209aa3fc75d78f6fe395117a9ed9e7753ec02`.

```powershell
$state = 'D:/Temp/plugent-run2-74657f3'
$rev = '74657f39453061bec946dabc406d0d0f42833e17'
docker build --progress plain --build-arg "PLUGENT_REVISION=$rev" --build-arg 'NODE_OPTIONS=--max-old-space-size=4096 --openssl-legacy-provider' -f "$state/source/docker/Dockerfile" -t plugentbrain:run2-74657f3 "$state/source"
docker run --rm --network none --entrypoint cat plugentbrain:run2-74657f3 /app/.git_sha
```

Started isolated Compose project `plugent-run2-minified` on loopback port 3368. Applied `db:chatwoot_prepare` and the restricted PostgreSQL runtime role, then booted Rails and Sidekiq. The first attempt reached native installation onboarding instead of login. Completing the normal setup in Edge with a fictional installation Owner enabled the sign-in walkthrough.

Ran `node "$state/browser.cjs"` using local Playwright and Edge. This scratch harness extends the [tracked Test Chat walkthrough](../../PlugentBrain/script/plugent_p205_browser.cjs). At 1440 px and 360 px, Edge loaded `/vite/assets/dashboard-Cf6CscO1.js`. Both viewport checks covered Owner Test Chat, the “What this reply used” panel, different verified prices for the same SKU in separate shops, the saved delivery fee on the next turn, Staff and foreign-shop denial, no-match handling, and reset. Test fee settings were restored. Gazipur requested the area or thana without quoting a fee. Payment proof showed the handoff state without confirming payment.

M058 matched the fixed Bangla text shipped at `74657f3`, displayed “Would hand off,” and suppressed the next sales reply. Production Sidekiq logged two sanitized safety events with zero provider calls, one per viewport. The standalone probe on the synthetic `plugent_p202_probe` database passed exact text, zero model calls, repeat emergency handling, sales suppression, and safety-log privacy. [Standalone probe](../../PlugentBrain/script/plugent_p203_m058.rb)

The browser recorded zero attempted external destinations and no live message, order or booking submissions. The service network was internal and had no configured provider keys. Test Chat used preview-only jobs with no real staff notification. Browser interception covers browser requests. The internal network restricts delivery and does not prove the absence of every server-side attempt.

## Provider and evaluation boundaries

See [Gemini limits and credential check](GEMINI_LIMITS.md). No new provider requests were needed. No frozen scoring files or code were changed. DEV remains 33 full, 3 partial and 3 failed of 39 scored, with M058 excluded; LOCKED remains 7 full, 5 partial and 8 failed of 20. The separate 48-case text holdout was untouched. [DEV](MESSY_V2_DEV.md) · [LOCKED](MESSY_V2_LOCKED.md)

## Remaining Phase 2 work

- P2-04 needs implementation and a frozen photo-only evaluation after design approval.
- P2-05b needs the private upload, verified item cards, on/off control, fallback and deletion checks.
- P2-06 needs combined text and photo acceptance, including rollback, provider fallback and tenant isolation. Review the known locked text gaps before accepting a pilot. [Photo plan](P2-04_PHOTO_PLAN.md) · [Open issues](OPEN_ISSUES.md)

## Follow-up on the independent PC text review · 10 December 2026

The Linux Mint report `Plugent-PC-test-2026-12-10.md` identified seven ordinary evaluation misses at `c0f41cc`. All seven reproduced on the newer `60db332` baseline. We ran the 152 ordinary rows through the existing Rails review runner in a synthetic database using `gate1_runtime` and a separate Redis instance, with provider credentials cleared.

| Cases | Result after the fix |
| --- | --- |
| E16-bn, E16-banglish, E16-en, E16-mixed | No match and no sources when the shop has no red coat. In a separate check, adding a verified red coat returned it in Bangla, Banglish and English. The same query in the other shop still had no match. A broad jacket search continued to return results. |
| Q008 | Returned the saved BDT 120 outside-Dhaka delivery fee and stated that the arrival time could not be confirmed. |
| Q016 | Returned the saved COD policy without making an assumption about advance payment. |
| Q030 | Asked which product the advertised offer referred to without confirming the offer. |

All seven passed with zero provider calls. The ordinary review improved from **136/152 to 143/152**, with no new failures. The nine baseline misses still present were E24 in all four languages, Q009, Q010, Q021, Q024 and Q046. The runner flagged Q021 as critical in both runs. The frozen evaluations and reserved holdout remained untouched.

### Closure of the nine remaining text misses

The ordinary review passed **152/152** after the second round, with zero critical flags and zero provider calls. We used the same synthetic shops, restricted database role and ordinary evaluation rows. The reserved holdout was left untouched.

- **Q021** now returns the lower-priced Mini Blender at BDT 1,900. The follow-up uses the remembered product to find an in-stock, visible alternative in the same shop and category.
- **Q009 and Q010** ask for the delivery area on the first ambiguous message. Multiple delivery clauses in a single turn no longer trigger an immediate handoff.
- **Q024** treats the amount and product category as one budget request and returns only in-budget items.
- **Q046** states that the order lookup cannot be confirmed and directs the buyer to shop staff without inventing a status or delivery date.
- **E24** suppresses the automated reply at the preview rate limit in all four language variants. Owner Test Chat displays a wait notice for that turn.
