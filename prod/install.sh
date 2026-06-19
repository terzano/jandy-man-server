#!/usr/bin/env bash
#
# Production installer for the Jandy valve server.
# Target: Orange Pi RV2 running Ubuntu 24.04 LTS (Noble).
#
# Usage (from a checkout of this repo):
#   sudo ./prod/install.sh
#
# Idempotent: safe to re-run to redeploy code and restart the service.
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

echo "==> [1/8] Creating 'gpio' group and service user '${APP_USER}'"
getent group gpio >/dev/null || groupadd --system gpio
if ! id -u "${APP_USER}" >/dev/null 2>&1; then
  useradd --system --create-home --shell /usr/sbin/nologin --groups gpio "${APP_USER}"
fi
usermod -aG gpio "${APP_USER}"

echo "==> [2/8] Installing system packages"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
# build tools help when RISC-V prebuilt wheels are unavailable and must compile.
apt-get install -y -qq python3 python3-dev build-essential git curl rsync

echo "==> [3/8] Deploying code to ${APP_DIR}"
mkdir -p "${APP_DIR}"
rsync -a --delete \
  --exclude '.git' --exclude '.venv' --exclude '__pycache__' --exclude '.env' \
  "${REPO_ROOT}/" "${APP_DIR}/"
chown -R "${APP_USER}:${APP_USER}" "${APP_DIR}"

echo "==> [4/8] Installing uv for ${APP_USER} (if missing)"
if ! sudo -u "${APP_USER}" -H bash -lc 'command -v uv >/dev/null 2>&1 || [ -x "$HOME/.local/bin/uv" ]'; then
  sudo -u "${APP_USER}" -H bash -lc 'curl -LsSf https://astral.sh/uv/install.sh | sh'
fi
UV_BIN="$(sudo -u "${APP_USER}" -H bash -lc 'command -v uv 2>/dev/null || echo "$HOME/.local/bin/uv"')"

echo "==> [5/8] Syncing dependencies into ${APP_DIR}/.venv"
sudo -u "${APP_USER}" -H bash -lc "cd '${APP_DIR}' && '${UV_BIN}' sync --no-dev"

echo "==> [6/8] Ensuring ${APP_DIR}/.env exists"
if [ ! -f "${APP_DIR}/.env" ]; then
  cp "${APP_DIR}/.env.example" "${APP_DIR}/.env"
  chown "${APP_USER}:${APP_USER}" "${APP_DIR}/.env"
  echo "    Created ${APP_DIR}/.env from .env.example — EDIT IT for your wiring (RELAY_PINS, TRAVEL_TIME_SECONDS, ...)."
fi

echo "==> [7/8] Installing udev rule for non-root GPIO access"
install -m 0644 "${SCRIPT_DIR}/99-gpio.rules" /etc/udev/rules.d/99-gpio.rules
udevadm control --reload-rules && udevadm trigger || true

echo "==> [8/8] Installing and starting systemd service"
install -m 0644 "${SCRIPT_DIR}/${SERVICE_NAME}" "/etc/systemd/system/${SERVICE_NAME}"
systemctl daemon-reload
systemctl enable "${SERVICE_NAME}"
systemctl restart "${SERVICE_NAME}"

echo
echo "==> Done."
systemctl --no-pager --full status "${SERVICE_NAME}" || true
echo
echo "Next steps:"
echo "  1. Edit ${APP_DIR}/.env for your wiring, then: sudo systemctl restart ${SERVICE_NAME}"
echo "  2. Follow logs:  journalctl -u ${SERVICE_NAME} -f"
echo "  3. Test:         curl http://localhost:\${PORT:-8080}/status"
