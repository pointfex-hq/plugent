$p=Join-Path $env:TEMP 'plugent-t1-isolated'
Get-Content -Raw -Encoding utf8 (Join-Path $PSScriptRoot 'fallback-manual-approval.rb') |
    docker exec -i -e POSTGRES_DATABASE=plugent_quality_stage -e REDIS_URL=redis://plugent-t1-redis:6379/15 -e GEMINI_API_KEY= -e PLUGENT_GEMINI_MODEL= -e OPENAI_API_KEY= -e GROQ_API_KEY= plugent-t1-review bundle exec rails runner -
exit $LASTEXITCODE
