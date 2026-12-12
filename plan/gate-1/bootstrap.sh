#!/usr/bin/env bash
set -euo pipefail
umask 077
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

gate1_dir="${XDG_STATE_HOME:-$HOME/.local/state}/plugent-gate1"
mkdir -p -- "$gate1_dir"
chmod 700 -- "$gate1_dir"
gate1_env="$gate1_dir/compose.env"
if [[ ! -f "$gate1_env" ]]; then
  for key in SECRET_KEY_BASE MIGRATOR_PASSWORD RUNTIME_PASSWORD REDIS_PASSWORD; do
    printf 'GATE1_%s=%s\n' "$key" "$(openssl rand -hex 32)"
  done > "$gate1_env"
fi

if docker info >/dev/null 2>&1; then
  docker_cmd=(docker)
else
  printf '%s\n' 'Docker requires sudo on this machine. Run this from your normal terminal.'
  sudo -v
  docker_cmd=(sudo docker)
fi

compose() {
  "${docker_cmd[@]}" compose --env-file "$gate1_env" -p plugent-gate1 "$@"
}

compose --profile setup config --quiet
compose up -d --wait postgres redis mailpit
compose run --rm migrate
compose exec -T postgres psql -X -U gate1_migrator -d plugent_gate1 -f /gate1/restricted-runtime.sql
compose up -d rails sidekiq
compose ps
for attempt in {1..45}; do
  if curl -fsS http://localhost:3300/health >/dev/null 2>&1; then
    printf '%s\n' 'Chatwoot health HTTP passed: http://localhost:3300/health' 'Chatwoot: http://localhost:3300' 'Mailpit: http://localhost:3802'
    exit 0
  fi
  sleep 2
done
printf '%s\n' 'Rails did not reach HTTP readiness. Inspect Compose rails and sidekiq logs.' >&2
exit 1
