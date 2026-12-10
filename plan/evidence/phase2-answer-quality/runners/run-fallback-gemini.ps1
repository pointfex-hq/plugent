$ErrorActionPreference = 'Stop'
if (-not $env:GEMINI_API_KEY) { throw 'Set GEMINI_API_KEY in the private process environment' }
$work = Join-Path $env:TEMP 'plugent-t1-isolated'
New-Item -ItemType Directory -Force -Path $work | Out-Null

docker network connect bridge plugent-t1-review
if ($LASTEXITCODE) { throw 'Could not attach the isolated smoke network' }
try {
    $result = Get-Content -Raw -Encoding utf8 (Join-Path $PSScriptRoot 'gemini-smoke.rb') |
        docker exec -i -e POSTGRES_DATABASE=plugent_quality_stage -e GEMINI_API_KEY -e PLUGENT_GEMINI_MODEL=gemini-3.1-flash-lite -e GROQ_API_KEY= -e OPENAI_API_KEY= plugent-t1-review bundle exec rails runner -
    $status = $LASTEXITCODE
    $result | Where-Object { $_ -match '^\{"model":' } |
        Tee-Object -FilePath (Join-Path $work 'fallback-gemini-reproduction.log')
    exit $status
} finally {
    docker network disconnect bridge plugent-t1-review
}
