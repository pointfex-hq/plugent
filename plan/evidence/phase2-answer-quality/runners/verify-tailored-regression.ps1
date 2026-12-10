$ErrorActionPreference='Stop'
$scratch=Join-Path $env:TEMP 'plugent-t1-isolated'
function Run-Probe($name,$database,$redis) {
  $output=Get-Content -Raw -Encoding utf8 "PlugentBrain/script/$name.rb" | docker exec -i -e "POSTGRES_DATABASE=$database" -e "REDIS_URL=redis://plugent-t1-redis:6379/$redis" -e GEMINI_API_KEY= -e PLUGENT_GEMINI_MODEL= -e OPENAI_API_KEY= -e GROQ_API_KEY= plugent-t1-review bundle exec rails runner -
  $code=$LASTEXITCODE
  $output | Set-Content -Encoding utf8NoBOM (Join-Path $scratch "$name.log")
  if ($code) { $output | Select-Object -Last 15; throw "$name failed with exit $code" }
  $passes=@($output | Where-Object { $_ -match '^PASS ' })
  "$name reports $($passes.Count) passing checks"
  $passes
  $output | Where-Object { $_ -match '^\{"(?:summary|review)":' }
}
& (Join-Path $PSScriptRoot 'verify-tailored-ordinary.ps1')
Run-Probe plugent_p203_probe plugent_p202_probe 9
Run-Probe plugent_p203_m058 plugent_p202_probe 9
