# Production deployment — Orange Pi RV2 / Ubuntu 24.04 LTS (Noble)

Run the Jandy valve server as a managed `systemd` service on an Orange Pi RV2
running Ubuntu 24.04 LTS (Noble, RISC-V). The Home Assistant integration then
reaches it over the LAN at `http://<pi-ip>:8080`.

## Contents

| File | Purpose |
|---|---|
| `install.sh` | One-shot installer: user, deps, code, `.venv`, udev rule, service. |
| `update.sh` | Redeploy latest code + deps and restart the service. |
| `uninstall.sh` | Stop/remove the service (leaves code and user). |
| `jandy-man-server.service` | systemd unit. |
| `99-gpio.rules` | udev rule granting the `gpio` group access to GPIO devices. |

## ⚠️ GPIO support — read first

The RV2 is **RISC-V**, and `OPi.GPIO` was written for ARM Orange Pi boards. Before
relying on this in production, verify on the board that:

1. `OPi.GPIO` imports and can drive a pin (`python -c "import OPi.GPIO"`).
2. The correct **pin-numbering mode** is used. `app/valves.py` currently calls
   `GPIO.setmode(GPIO.BCM)` with the pins from `RELAY_PINS`. `OPi.GPIO` often
   needs a board-specific scheme (`GPIO.SUNXI` or a custom map) instead — adjust
   `setmode()` and the pin values in `.env` to match the RV2's header.
3. The GPIO character device (`/dev/gpiochipN`) is reachable by the `gpio` group
   (the udev rule below handles this). If `OPi.GPIO` uses legacy sysfs
   (`/sys/class/gpio`) and non-root access fails, see *Troubleshooting*.

Validate the wiring with the actual relays/valves before trusting automations.

## Quick install (scripted)

From a checkout of this repo on the Pi:

```bash
git clone https://github.com/terzano/jandy-man-server.git
cd jandy-man-server
sudo ./prod/install.sh
# edit your wiring/config:
sudo nano /opt/jandy-man-server/.env
sudo systemctl restart jandy-man-server
```

### What `install.sh` does

1. Creates the `gpio` group and a system user `jandy` (member of `gpio`).
2. Installs `python3`, `python3-dev`, `build-essential`, `git`, `curl`, `rsync`
   (build tools cover the case where a RISC-V wheel must be compiled).
3. Copies the repo to `/opt/jandy-man-server` (excluding `.git`, `.venv`, `.env`).
4. Installs `uv` for the `jandy` user (if missing).
5. `uv sync --no-dev` → creates `/opt/jandy-man-server/.venv`.
6. Creates `/opt/jandy-man-server/.env` from `.env.example` (if absent).
7. Installs the udev rule for non-root GPIO access.
8. Installs, enables, and starts the `systemd` service.

It is idempotent — re-running redeploys and restarts.

## Configuration

All runtime config is in `/opt/jandy-man-server/.env` (see `../.env.example`):

```dotenv
RELAY_PINS=2,3,4,17          # valve_a open, valve_a close, valve_b open, valve_b close
RELAY_ACTIVE_LOW=true        # relay energises on GPIO LOW (most boards)
TRAVEL_TIME_SECONDS=30       # MEASURE the real actuator and add margin
HOST=0.0.0.0                 # bind all interfaces so HA can reach it
PORT=8080
```

After editing: `sudo systemctl restart jandy-man-server`.

## Managing the service

```bash
sudo systemctl status jandy-man-server     # state
sudo systemctl restart jandy-man-server    # restart (after .env/code changes)
sudo systemctl stop jandy-man-server       # stop
journalctl -u jandy-man-server -f          # follow logs (loguru → stdout → journal)
```

The unit runs as `jandy`, restarts on failure (`Restart=always`), and starts on
boot (`WantedBy=multi-user.target`).

## Verify

```bash
curl http://localhost:8080/status
# {"mode":"pool","moving":false}

curl -X POST http://localhost:8080/mode \
     -H 'Content-Type: application/json' -d '{"mode":"spa"}'
# 202; GET /status now shows {"mode":"spa","moving":true} until travel completes
```

From Home Assistant, add the integration with host = the Pi's LAN IP, port = `PORT`.

## Networking / firewall

If `ufw` is enabled, allow the port (ideally scoped to the LAN):

```bash
sudo ufw allow from 192.168.0.0/16 to any port 8080 proto tcp
```

A static IP / DHCP reservation for the Pi is recommended so the HA integration's
host doesn't change.

## Updating

```bash
cd jandy-man-server && git pull
sudo ./prod/update.sh        # redeploys code, uv sync, restarts service
```

`update.sh` preserves `/opt/jandy-man-server/.env` and the existing `.venv`.

## Uninstall

```bash
sudo ./prod/uninstall.sh                       # remove service + udev rule
# full teardown (optional):
sudo rm -rf /opt/jandy-man-server && sudo userdel -r jandy
```

## Troubleshooting

- **`ModuleNotFoundError: OPi.GPIO`** — the dependency is gated to `riscv64` in
  `pyproject.toml`; confirm `uname -m` reports `riscv64` and re-run `uv sync`.
- **Permission denied on GPIO as `jandy`** — confirm `jandy` is in `gpio`
  (`groups jandy`), the udev rule is present (`/etc/udev/rules.d/99-gpio.rules`),
  and re-trigger (`sudo udevadm control --reload-rules && sudo udevadm trigger`).
  If `OPi.GPIO` uses legacy sysfs and still fails, as a last resort run the
  service as root: set `User=root` in the unit (remove `User=jandy`/`Group`/
  `SupplementaryGroups`), then `sudo systemctl daemon-reload && sudo systemctl restart jandy-man-server`.
- **Port already in use** — change `PORT` in `.env`, or find the holder with
  `sudo ss -ltnp | grep :8080`.
- **Service won't start** — `journalctl -u jandy-man-server -e` shows the Python
  traceback; the most common cause is a GPIO/`setmode` mismatch (see the GPIO
  note above).
- **Wrong valve direction** — pool/spa are swapped: flip `MODE_RELAY` in
  `app/config.py`, or re-order `RELAY_PINS` in `.env`.
