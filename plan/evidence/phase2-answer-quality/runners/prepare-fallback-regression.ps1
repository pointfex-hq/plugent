$ErrorActionPreference = 'Stop'
if (-not $env:PLUGENT_EVIDENCE_MIGRATOR_PASSWORD) {
    throw 'Set the isolated migration password in PLUGENT_EVIDENCE_MIGRATOR_PASSWORD'
}
$archived = 'plugent_p202_probe_' + (Get-Date -Format 'yyyyMMddHHmmss')
docker exec plugent-t1-postgres psql -X -v ON_ERROR_STOP=1 -U gate1_migrator -d postgres -c "ALTER DATABASE plugent_p202_probe RENAME TO $archived" -c 'CREATE DATABASE plugent_p202_probe TEMPLATE plugent_t1_spec'
if ($LASTEXITCODE) { throw 'Could not prepare the isolated database' }

$previous = $env:POSTGRES_PASSWORD
try {
    $env:POSTGRES_PASSWORD = $env:PLUGENT_EVIDENCE_MIGRATOR_PASSWORD
    docker exec -e POSTGRES_DATABASE=plugent_p202_probe -e POSTGRES_USERNAME=gate1_migrator -e POSTGRES_PASSWORD -e GEMINI_API_KEY= -e GROQ_API_KEY= -e OPENAI_API_KEY= plugent-t1-review bundle exec rails db:migrate
    if ($LASTEXITCODE) { throw 'Isolated migrations failed' }
} finally {
    $env:POSTGRES_PASSWORD = $previous
}
Get-Content -Raw -Encoding utf8 (Join-Path $PSScriptRoot 'seed-fictional-owners.rb') |
    docker exec -i -e POSTGRES_DATABASE=plugent_p202_probe -e REDIS_URL=redis://plugent-t1-redis:6379/9 -e GEMINI_API_KEY= -e GROQ_API_KEY= -e OPENAI_API_KEY= plugent-t1-review bundle exec rails runner -
if ($LASTEXITCODE) { throw 'Isolated fixtures failed' }
