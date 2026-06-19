#!/usr/bin/env bash
#
# Start the Jandy valve server for local development with hot-reload.
# On the Orange Pi RV2 it uses the real wiringOP GPIO. On a non-RISC-V machine it
# auto-enables the in-memory GPIO mock (GPIO_MOCK=1) so the app still boots.
#
set -euo pipefail

# Always run from the repo root so `app` imports and .env resolve.
cd "$(dirname "$0")"

# Load .env (for HOST/PORT/GPIO_MOCK) if present, so the dev bind matches config.
if [ -f .env ]; then
  set -a
  # shellcheck disable=SC1091
  . ./.env
  set +a
fi

# On a non-RISC-V host, default to the GPIO mock so the app can boot without the
# board. An explicit GPIO_MOCK (from .env or the environment) always wins.
if [ "$(uname -m)" != "riscv64" ] && [ -z "${GPIO_MOCK:-}" ]; then
  export GPIO_MOCK=1
  echo "dev.sh: non-RISC-V host detected — enabling GPIO_MOCK=1 (no real hardware)"
fi

# Install/refresh dependencies into the project's .venv.
uv sync

# Serve with auto-reload on code changes.
exec uv run uvicorn app.main:app --reload \
  --host "${HOST:-0.0.0.0}" \
  --port "${PORT:-8080}"
