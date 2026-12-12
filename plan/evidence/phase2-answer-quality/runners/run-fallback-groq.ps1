param([ValidateSet('smoke','evaluation')][string]$Stage)
$ErrorActionPreference='Stop'
$p=Join-Path $env:TEMP 'plugent-t1-isolated'
foreach ($name in 'fallback-groq-adapter.rb','fallback-owner-workflow.rb','fallback-quality-cases.rb') {
  if (Test-Path (Join-Path $PSScriptRoot $name)) {
    docker cp (Join-Path $p $name) "plugent-t1-review:/tmp/$name"
    if ($LASTEXITCODE) {throw 'Evaluation harness copy failed'}
  }
}
if (-not $env:GROQ_API_KEY) {throw 'Set GROQ_API_KEY in the private process environment'}
try {
  docker network connect bridge plugent-t1-review
  if ($LASTEXITCODE) {throw 'Could not attach evaluation network'}
  $result = docker exec -e POSTGRES_DATABASE=plugent_quality_stage -e REDIS_URL=redis://plugent-t1-redis:6379/14 -e GEMINI_API_KEY= -e PLUGENT_GEMINI_MODEL= -e OPENAI_API_KEY= -e GROQ_API_KEY -e "PLUGENT_FICTIONAL_STAGE=$Stage" plugent-t1-review bundle exec rails runner "load '/tmp/fallback-groq-adapter.rb'; load '/tmp/fallback-owner-workflow.rb'"
  $status=$LASTEXITCODE
  $result | Where-Object { $_ -match '^\{"(?:test|check|summary)' } | Tee-Object -FilePath (Join-Path $p "fallback-groq-$Stage.log")
  exit $status
} finally {
  docker network disconnect bridge plugent-t1-review
  Remove-Item Env:GROQ_API_KEY -ErrorAction SilentlyContinue
}
