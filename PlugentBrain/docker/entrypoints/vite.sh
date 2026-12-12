#!/bin/sh
set -x

pnpm install --frozen-lockfile --prefer-offline || exit $?

echo "Ready to run Vite development server."

exec "$@"
