#!/usr/bin/env bash
#
# Redeploy the latest code and restart the service.
# Run from an up-to-date checkout of this repo:
#   git pull && sudo ./prod/update.sh
#
set -euo pipefail

APP_NAME="jandy-man-server"
APP_USER="jandy"
APP_DIR="/opt/${APP_NAME}"
SERVICE_NAME="${APP_NAME}.service"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

if [ "$(id -u)" -ne 0 ]; then
  echo "ERROR: run as root:  sudo $0" >&2
  exit 1
fi

echo "==> Syncing code to ${APP_DIR} (preserving .env and .venv)"
rsync -a --delete \
  --exclude '.git' --exclude '.venv' --exclude '__pycache__' --exclude '.env' \
  "${REPO_ROOT}/" "${APP_DIR}/"
chown -R "${APP_USER}:${APP_USER}" "${APP_DIR}"

echo "==> Updating dependencies"
UV_BIN="$(sudo -u "${APP_USER}" -H bash -lc 'command -v uv 2>/dev/null || echo "$HOME/.local/bin/uv"')"
sudo -u "${APP_USER}" -H bash -lc "cd '${APP_DIR}' && '${UV_BIN}' sync --no-dev"

echo "==> Restarting service"
systemctl restart "${SERVICE_NAME}"
systemctl --no-pager status "${SERVICE_NAME}" | head -n 5 || true
echo "==> Updated. Logs: journalctl -u ${SERVICE_NAME} -f"
