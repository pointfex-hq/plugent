param([Parameter(Mandatory)][ValidateSet('gemini','groq')][string]$Provider)

$ErrorActionPreference = 'Stop'
$key = if ($Provider -eq 'gemini') { 'GEMINI_API_KEY' } else { 'GROQ_API_KEY' }
$other = if ($Provider -eq 'gemini') { 'GROQ_API_KEY' } else { 'GEMINI_API_KEY' }
$model = if ($Provider -eq 'gemini') { 'PLUGENT_GEMINI_MODEL' } else { 'PLUGENT_GROQ_MODEL' }
if (-not [Environment]::GetEnvironmentVariable($key) -or -not [Environment]::GetEnvironmentVariable($model)) {
    throw "Set $key and $model in the private process environment"
}
docker network connect bridge plugent-t1-review
if ($LASTEXITCODE) { throw 'Could not attach the isolated smoke network' }
try {
    $output = Get-Content -Raw -Encoding utf8 PlugentBrain/script/plugent_provider_quality_smoke.rb |
        docker exec -i -e POSTGRES_DATABASE=plugent_quality_stage -e REDIS_URL=redis://plugent-t1-redis:6379/8 -e "PLUGENT_PRIMARY_PROVIDER=$Provider" -e PLUGENT_FALLBACK_PROVIDER= -e $key -e "$other=" -e $model -e OPENAI_API_KEY= plugent-t1-review bundle exec rails runner -
    $status = $LASTEXITCODE
    $output | Where-Object { $_ -match '^\{"model":' }
    exit $status
} finally {
    docker network disconnect bridge plugent-t1-review
}
