#!/usr/bin/env bash
#
# Start the Jandy valve server for local development with hot-reload.
# Intended to run on the Orange Pi RV2 (where wiringOP-Python is installed). On
# a non-RISC-V machine the app will fail at `import wiringpi` unless a GPIO mock
# is provided.
#
set -euo pipefail

# Always run from the repo root so `app` imports and .env resolve.
cd "$(dirname "$0")"

# Load .env (for HOST/PORT) if present, so the dev bind matches your config.
if [ -f .env ]; then
  set -a
  # shellcheck disable=SC1091
  . ./.env
  set +a
fi

# Install/refresh dependencies into the project's .venv.
uv sync

# Serve with auto-reload on code changes.
exec uv run uvicorn app.main:app --reload \
  --host "${HOST:-0.0.0.0}" \
  --port "${PORT:-8080}"
