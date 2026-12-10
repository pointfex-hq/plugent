param(
    [Parameter(Mandatory)][ValidateSet('local','groq','gemini')][string]$Provider,
    [Parameter(Mandatory)][string]$OutputPath,
    [string]$FixturePath = (Join-Path (Split-Path -Parent $PSScriptRoot) 'fresh-conversations.json')
)

$ErrorActionPreference = 'Stop'
docker cp $FixturePath plugent-t1-review:/tmp/plugent-fresh-conversations.json
if ($LASTEXITCODE) { throw 'Could not copy fictional case fixture' }
docker cp (Join-Path $PSScriptRoot 'fresh-evaluation.rb') plugent-t1-review:/tmp/plugent-fresh-evaluation.rb
if ($LASTEXITCODE) { throw 'Could not copy evaluation script' }

$selected = switch ($Provider) {
    'groq' { 'GROQ_API_KEY'; 'PLUGENT_GROQ_MODEL' }
    'gemini' { 'GEMINI_API_KEY'; 'PLUGENT_GEMINI_MODEL' }
}
foreach ($name in $selected) {
    if (-not [Environment]::GetEnvironmentVariable($name)) { throw "Missing private environment variable $name" }
}
$arguments = @('-e', 'OPENAI_API_KEY=', '-e', "PLUGENT_EVAL_PATH=$Provider", '-e', "PLUGENT_PRIMARY_PROVIDER=$Provider",
               '-e', 'PLUGENT_FALLBACK_PROVIDER=', '-e', 'POSTGRES_DATABASE=plugent_quality_stage',
               '-e', 'REDIS_URL=redis://plugent-t1-redis:6379/4', '-e', 'PLUGENT_EVAL_FIXTURE=/tmp/plugent-fresh-conversations.json')
foreach ($name in 'GEMINI_API_KEY','GROQ_API_KEY','PLUGENT_GEMINI_MODEL','PLUGENT_GROQ_MODEL') {
    if ($selected -contains $name) { $arguments += @('-e', $name) }
    else { $arguments += @('-e', "$name=") }
}

if ($Provider -ne 'local') {
    docker network connect bridge plugent-t1-review
    if ($LASTEXITCODE) { throw 'Could not attach isolated evaluation network' }
}
try {
    docker exec @arguments plugent-t1-review bundle exec rails runner /tmp/plugent-fresh-evaluation.rb |
        Where-Object { $_ -match '^\{"case_id":' } | Set-Content -Encoding utf8NoBOM $OutputPath
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    $rows = @(Get-Content $OutputPath)
    if ($rows.Count -ne 110) { throw "Expected 110 turns, recorded $($rows.Count)" }
    "$Provider recorded $($rows.Count) turns"
} finally {
    if ($Provider -ne 'local') { docker network disconnect bridge plugent-t1-review }
}
