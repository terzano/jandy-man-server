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

echo "==> [1/10] Creating 'gpio' group and service user '${APP_USER}'"
getent group gpio >/dev/null || groupadd --system gpio
if ! id -u "${APP_USER}" >/dev/null 2>&1; then
  useradd --system --create-home --shell /usr/sbin/nologin --groups gpio "${APP_USER}"
fi
usermod -aG gpio "${APP_USER}"

echo "==> [2/10] Installing system packages"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
# swig + python3-dev + build-essential are needed to build wiringOP-Python.
apt-get install -y -qq python3 python3-dev python3-setuptools build-essential \
  swig git curl rsync

echo "==> [3/10] Deploying code to ${APP_DIR}"
mkdir -p "${APP_DIR}"
rsync -a --delete \
  --exclude '.git' --exclude '.venv' --exclude '__pycache__' --exclude '.env' \
  "${REPO_ROOT}/" "${APP_DIR}/"
chown -R "${APP_USER}:${APP_USER}" "${APP_DIR}"

echo "==> [4/10] Installing uv for ${APP_USER} (if missing)"
if ! sudo -u "${APP_USER}" -H bash -lc 'command -v uv >/dev/null 2>&1 || [ -x "$HOME/.local/bin/uv" ]'; then
  sudo -u "${APP_USER}" -H bash -lc 'curl -LsSf https://astral.sh/uv/install.sh | sh'
fi
UV_BIN="$(sudo -u "${APP_USER}" -H bash -lc 'command -v uv 2>/dev/null || echo "$HOME/.local/bin/uv"')"

echo "==> [5/10] Syncing Python dependencies into ${APP_DIR}/.venv"
sudo -u "${APP_USER}" -H bash -lc "cd '${APP_DIR}' && '${UV_BIN}' sync --no-dev"

echo "==> [6/10] Installing wiringOP (the 'gpio' CLI) if not present"
# Per the Orange Pi RV2 wiki, build the 'next' branch from source. The official
# Orange Pi image usually ships it already, so skip when the 'gpio' tool exists.
if command -v gpio >/dev/null 2>&1; then
  echo "    wiringOP already installed: $(command -v gpio); skipping build."
else
  [ -d /usr/src/wiringOP ] || \
    git clone -b next https://github.com/orangepi-xunlong/wiringOP.git /usr/src/wiringOP
  ( cd /usr/src/wiringOP && ./build clean && ./build )
fi
gpio -v 2>/dev/null | head -n 1 || true

echo "==> [7/10] Installing wiringOP-Python into the venv if missing"
# Not on PyPI. Per the wiki: clone (--recursive for the bundled wiringOP
# submodule), generate the SWIG bindings, then install. We install into the
# project venv so the app can `import wiringpi`. Idempotent: skip if already there.
VENV_PY="${APP_DIR}/.venv/bin/python"
if sudo -u "${APP_USER}" -H "${VENV_PY}" -c "import wiringpi" >/dev/null 2>&1; then
  echo "    wiringpi already importable in the venv; skipping build."
else
  APP_HOME="$(sudo -u "${APP_USER}" -H bash -lc 'echo "$HOME"')"
  sudo -u "${APP_USER}" -H bash -lc "
    set -euo pipefail
    mkdir -p '${APP_HOME}/build' && cd '${APP_HOME}/build'
    rm -rf wiringOP-Python
    # 'next' branch for newer boards (RV2); fall back to the default branch.
    git clone -b next --recursive https://github.com/orangepi-xunlong/wiringOP-Python.git 2>/dev/null \
      || git clone --recursive https://github.com/orangepi-xunlong/wiringOP-Python.git
    cd wiringOP-Python
    '${VENV_PY}' generate-bindings.py > bindings.i
    '${UV_BIN}' pip install --python '${VENV_PY}' setuptools
    '${VENV_PY}' setup.py install
  "
fi

echo "==> [8/10] Ensuring ${APP_DIR}/.env exists"
if [ ! -f "${APP_DIR}/.env" ]; then
  cp "${APP_DIR}/.env.example" "${APP_DIR}/.env"
  chown "${APP_USER}:${APP_USER}" "${APP_DIR}/.env"
  echo "    Created ${APP_DIR}/.env from .env.example — EDIT IT for your wiring."
  echo "    Run 'gpio readall' to confirm the GPIO numbers for RELAY_PINS."
fi

echo "==> [9/10] Installing udev rule for non-root GPIO access"
install -m 0644 "${SCRIPT_DIR}/99-gpio.rules" /etc/udev/rules.d/99-gpio.rules
udevadm control --reload-rules && udevadm trigger || true

echo "==> [10/10] Installing and starting systemd service"
install -m 0644 "${SCRIPT_DIR}/${SERVICE_NAME}" "/etc/systemd/system/${SERVICE_NAME}"
systemctl daemon-reload
systemctl enable "${SERVICE_NAME}"
systemctl restart "${SERVICE_NAME}"

echo
echo "==> Done."
systemctl --no-pager --full status "${SERVICE_NAME}" || true
echo
echo "Next steps:"
echo "  1. Confirm pin numbers:  gpio readall   (set RELAY_PINS in ${APP_DIR}/.env)"
echo "  2. Edit ${APP_DIR}/.env, then: sudo systemctl restart ${SERVICE_NAME}"
echo "  3. Follow logs:  journalctl -u ${SERVICE_NAME} -f"
echo "  4. Test:         curl http://localhost:\${PORT:-8080}/status"
