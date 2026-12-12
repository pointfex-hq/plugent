#!/usr/bin/env bash
set -euo pipefail
umask 077
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

reuse_image=false
if [[ ${1:-} == --reuse-image && $# == 1 ]]; then
  reuse_image=true
elif (( $# != 0 )); then
  printf '%s\n' 'Usage: reproduce-source.sh [--reuse-image]' >&2
  exit 2
fi

if docker info >/dev/null 2>&1; then
  docker_cmd=(docker)
elif [[ -t 0 ]]; then
  sudo -v
  docker_cmd=(sudo docker)
else
  printf '%s\n' 'Run this in a Docker-enabled team member terminal.' >&2
  exit 1
fi

release_sha=bd8fd880b44165deb1e44b1e832764747929e88b
image=plugent-gate1-source:4.20.3-ce
state="${XDG_STATE_HOME:-$HOME/.local/state}/plugent-gate1-repro"
mkdir -p -- "$state"
chmod 700 -- "$state"
if [[ "$reuse_image" == false ]]; then
  source_dir=$(mktemp -d "$state/source.XXXXXX")
  : "${GATE1_SOURCE_REMOTE:?Set GATE1_SOURCE_REMOTE to a local Git repository containing v4.20.3}"
  [[ -d "$GATE1_SOURCE_REMOTE" ]] || { echo 'A local source directory is required.' >&2; exit 1; }
  git -c protocol.allow=never -c protocol.file.allow=always clone --no-hardlinks --branch v4.20.3 -- "$GATE1_SOURCE_REMOTE" "$source_dir"
  actual_sha=$(git -C "$source_dir" rev-parse HEAD)
  if [[ "$actual_sha" != "$release_sha" ]]; then
    printf 'Unexpected source SHA: %s\n' "$actual_sha" >&2
    exit 1
  fi
  # Match the pinned upstream CE build job in the disposable source checkout.
  git -C "$source_dir" rm -q -r --ignore-unmatch -- enterprise spec/enterprise
  printf '\nENV CW_EDITION="ce"\n' >> "$source_dir/docker/Dockerfile"
  "${docker_cmd[@]}" build --file "$source_dir/docker/Dockerfile" --tag "$image" "$source_dir"
fi
built_sha=$("${docker_cmd[@]}" run --rm --entrypoint sh "$image" -ec '
  test "$CW_EDITION" = ce
  test ! -e /app/enterprise
  cat /app/.git_sha
')
[[ "$built_sha" == "$release_sha" ]]
"${docker_cmd[@]}" image inspect --format 'Built image ID: {{.Id}}' "$image"
printf 'Verified CE build commit: %s\n' "$built_sha"

env_file="$state/compose.env"
if [[ ! -f "$env_file" ]]; then
  for key in SECRET_KEY_BASE MIGRATOR_PASSWORD RUNTIME_PASSWORD REDIS_PASSWORD; do
    printf 'GATE1_%s=%s\n' "$key" "$(openssl rand -hex 32)"
  done > "$env_file"
fi
# Explicit Compose configuration survives sudo's environment reset.
runtime_env=$(mktemp "$state/runtime.XXXXXX")
printf 'GATE1_SOURCE_IMAGE=%s\nGATE1_WEB_PORT=3310\nGATE1_MAIL_PORT=3812\nGATE1_DB_PORT=35442\n' "$image" > "$runtime_env"
mv -f -- "$runtime_env" "$state/runtime.env"
unset GATE1_SOURCE_IMAGE GATE1_WEB_PORT GATE1_MAIL_PORT GATE1_DB_PORT
compose() {
  "${docker_cmd[@]}" compose -f compose.yaml -f source-repro.override.yaml \
    --env-file "$env_file" --env-file "$state/runtime.env" -p plugent-gate1-repro "$@"
}
compose --profile setup config --quiet
compose up -d --wait postgres redis mailpit
compose run --rm migrate
compose exec -T postgres psql -X -U gate1_migrator -d plugent_gate1 -f /gate1/restricted-runtime.sql
compose up -d rails sidekiq
compose ps
for attempt in {1..45}; do
  if health=$(curl -fsS --max-time 2 --write-out '\n%{http_code}' http://127.0.0.1:3310/health 2>/dev/null) &&
    [[ "$health" == $'{"status":"woot"}\n200' ]]; then
    printf '%s\n' 'Source-built CE /health: HTTP 200' 'Chatwoot: http://localhost:3310' 'Mailpit: http://localhost:3812'
    exit 0
  fi
  sleep 2
done
printf '%s\n' 'Source-built Rails did not reach HTTP readiness. Inspect the repro project rails and sidekiq logs.' >&2
exit 1
