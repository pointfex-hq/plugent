$ErrorActionPreference = 'Stop'
$scratch = Join-Path ([System.IO.Path]::GetTempPath()) 'plugent-t1-isolated'
$fixture = Join-Path $scratch 'ordinary.json'
$rows = @((Get-Content -Raw -Encoding utf8 docs/P2-01_TEST_CHAT_EVAL_V2.json |
    ConvertFrom-Json).cases | Where-Object split -eq 'eval')
if ($rows.Count -ne 152) { throw 'Expected 152 ordinary cases' }
@{cases = $rows} | ConvertTo-Json -Depth 20 -Compress | Set-Content -Encoding utf8NoBOM $fixture
docker cp $fixture plugent-t1-review:/tmp/plugent-ordinary.json
if ($LASTEXITCODE) { throw 'Ordinary fixture copy failed' }

$reviewEnv = @('-e', 'POSTGRES_DATABASE=plugent_p202_probe', '-e', 'REDIS_URL=redis://plugent-t1-redis:6379/9', '-e', 'GEMINI_API_KEY=', '-e', 'PLUGENT_GEMINI_MODEL=', '-e', 'OPENAI_API_KEY=', '-e', 'GROQ_API_KEY=')
$output = Get-Content -Raw -Encoding utf8 PlugentBrain/script/plugent_p203_review.rb |
    docker exec -i @reviewEnv -e P203_RUN=review -e P203_REVIEW_FILE=/tmp/plugent-ordinary.json plugent-t1-review bundle exec rails runner - 2> (Join-Path $scratch 'tailored-final.stderr')
if ($LASTEXITCODE) {
    Get-Content (Join-Path $scratch 'tailored-final.stderr') -Tail 20
    throw 'Ordinary review runner failed'
}
$results = @($output | Where-Object { $_ -match '^\{"id":' } | ForEach-Object { $_ | ConvertFrom-Json })
$results | ConvertTo-Json -Depth 16 | Set-Content -Encoding utf8NoBOM (Join-Path $scratch 'tailored-final.json')
$failures = @($results | Where-Object { -not $_.pass -or $_.critical -or $_.metrics.call_count -ne 0 })
$baselinePath = Join-Path $scratch 'quality-final.json'
$differences = @()
if (Test-Path $baselinePath) {
    $baseline = Get-Content -Raw $baselinePath | ConvertFrom-Json
    $differences = @(Compare-Object $baseline $results -Property id,pass,reason,critical)
    "Baseline verdict/reason differences: $($differences.Count)"
}
"Ordinary: $(@($results | Where-Object pass).Count)/$($results.Count) passed, $(@($results | Where-Object critical).Count) critical flags, $(($results.metrics.call_count | Measure-Object -Sum).Sum) provider calls"
$failures | Select-Object id,pass,reason,critical
$differences | Format-Table
if ($results.Count -ne 152 -or $failures.Count) { throw 'Ordinary review failed' }
