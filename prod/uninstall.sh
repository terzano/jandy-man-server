#!/usr/bin/env bash
#
# Stop and remove the systemd service. Leaves the code in /opt and the 'jandy'
# user/group intact (remove manually if you want a full teardown).
#   sudo ./prod/uninstall.sh
#
set -euo pipefail

APP_NAME="jandy-man-server"
APP_DIR="/opt/${APP_NAME}"
SERVICE_NAME="${APP_NAME}.service"

if [ "$(id -u)" -ne 0 ]; then
  echo "ERROR: run as root:  sudo $0" >&2
  exit 1
fi

echo "==> Stopping and disabling ${SERVICE_NAME}"
systemctl disable --now "${SERVICE_NAME}" 2>/dev/null || true

echo "==> Removing unit and udev rule"
rm -f "/etc/systemd/system/${SERVICE_NAME}"
rm -f /etc/udev/rules.d/99-gpio.rules
systemctl daemon-reload
udevadm control --reload-rules || true

echo "==> Service removed."
echo "    Code left at ${APP_DIR}; user 'jandy' and group 'gpio' left intact."
echo "    Full teardown (optional):  sudo rm -rf ${APP_DIR} && sudo userdel -r jandy"
