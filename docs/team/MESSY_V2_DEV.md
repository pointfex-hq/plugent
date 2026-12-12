# Messy v2 DEV review

The same 39 scored cases were manually assessed before and after the changes against the approved manifest, using the recorded Rails replies and sources. M058 was excluded pending approval. These are regression results because DEV informed the fixes.

| Run | Full | Partial | Fail | Excluded | Equal-weight language | Equal-weight shop type |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Before | 10 | 5 | 24 | 1 | 24.76% | 24.94% |
| After | 33 | 3 | 3 | 1 | 84.88% | 83.97% |

Full pass percentage uses all scored cases and excludes partial passes. No critical grounding or shop-isolation failures were observed. [Per-case replies and grades](../P2-03_MESSY_V2_DEV_RESULTS.jsonl)

Owners can set the custom catalogue field `assistant_aliases` on individual items through Catalogue Details → custom fields. Use commas or semicolons to separate aliases. The existing Owner-only update endpoint checks the type and length. Matching stays within each shop. A focused Rails test verified alias validation, Banglish normalization, session follow-up, separate budgets, compound replies, approved and unknown zones, and uncertainty about current opening. The handoff and wording suites passed again.

The known gaps before freeze are missing gift-wrap and model-specific repair answers, power-bank wording, and partial handling of payment questions and urgent service. M058 has an official-number citation and a pending draft only.

## Reproduce DEV and focused checks

Use the isolated synthetic database and copy the approved input to the path named by the runner. Do not rerun the locked set.

```powershell
$s = (Get-Content -Raw -Encoding UTF8 PlugentBrain/script/plugent_p203_review.rb).Replace('P203Review.new.run','')
$r = Get-Content -Raw -Encoding UTF8 PlugentBrain/script/plugent_p203_messy_v2.rb
($s + "`n" + $r) | docker exec -i -e POSTGRES_DATABASE=plugent_p202_probe -e P203_MESSY_SPLIT=dev $runner bundle exec rails runner -
Get-Content -Raw -Encoding UTF8 PlugentBrain/script/plugent_p203_review.rb | docker exec -i -e POSTGRES_DATABASE=plugent_p202_probe -e P203_RUN=messy_v2_regressions $runner bundle exec rails runner -
```

The one-time LOCKED run used the same runner with `P203_MESSY_SPLIT=locked` and the separately hashed 20-row file supplied via `P203_MESSY_INPUT`. [Freeze](MESSY_V2_FREEZE.md) · [Locked report](MESSY_V2_LOCKED.md)
