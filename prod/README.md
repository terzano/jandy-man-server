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

GPIO is driven via **wiringOP** (`import wiringpi`), the Orange Pi fork of
wiringPi and the vendor-supported library for the RV2. (`OPi.GPIO` is **not**
used — it only ships pin maps for ARM Allwinner Orange Pis, not this RISC-V
board.) `wiringpi` is built from source on the board by `install.sh` — it is not
a PyPI package. Before relying on this in production, verify on the board that:

1. `wiringpi` imports in the venv:
   `/opt/jandy-man-server/.venv/bin/python -c "import wiringpi"`.
2. The **pin numbers** are correct. `app/valves.py` uses
   `wiringpi.wiringPiSetupGpio()`, so `RELAY_PINS` must be the **"GPIO" column**
   of `gpio readall`. Run `gpio readall` on the board and set `RELAY_PINS` in
   `.env` accordingly.
3. The GPIO device is reachable by the `gpio` group (the udev rule below handles
   this). If non-root access still fails, see *Troubleshooting*.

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
2. Installs `python3`, `python3-dev`, `python3-setuptools`, `build-essential`,
   `swig`, `git`, `curl`, `rsync` (swig + build tools are needed to compile
   wiringOP-Python).
3. Copies the repo to `/opt/jandy-man-server` (excluding `.git`, `.venv`, `.env`).
4. Installs `uv` for the `jandy` user (if missing).
5. `uv sync --no-dev` → creates `/opt/jandy-man-server/.venv`.
6. Checks for the wiringOP `gpio` tool; if absent, clones the `next` branch and
   builds it (`./build clean && ./build`). Skipped when `gpio` already exists.
7. Installs **wiringOP-Python** into the venv if `import wiringpi` fails: clones
   `--recursive` (bundled wiringOP submodule), runs `generate-bindings.py`, then
   `setup.py install` into the venv. Not on PyPI.
8. Creates `/opt/jandy-man-server/.env` from `.env.example` (if absent).
9. Installs the udev rule for non-root GPIO access.
10. Installs, enables, and starts the `systemd` service.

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

- **`ModuleNotFoundError: wiringpi`** — wiringOP-Python didn't build/install into
  the venv. Re-run `sudo ./prod/install.sh` (step 7) and check `swig`,
  `python3-dev`, and `build-essential` are installed; confirm with
  `/opt/jandy-man-server/.venv/bin/python -c "import wiringpi"`.
- **Permission denied on GPIO as `jandy`** — confirm `jandy` is in `gpio`
  (`groups jandy`), the udev rule is present (`/etc/udev/rules.d/99-gpio.rules`),
  and re-trigger (`sudo udevadm control --reload-rules && sudo udevadm trigger`).
  If non-root access still fails, as a last resort run the service as root: set
  `User=root` in the unit (remove `User=jandy`/`Group`/`SupplementaryGroups`),
  then `sudo systemctl daemon-reload && sudo systemctl restart jandy-man-server`.
- **Port already in use** — change `PORT` in `.env`, or find the holder with
  `sudo ss -ltnp | grep :8080`.
- **Service won't start** — `journalctl -u jandy-man-server -e` shows the Python
  traceback; the most common cause is wrong `RELAY_PINS` (must match the "GPIO"
  column of `gpio readall`) or `wiringpi` missing from the venv.
- **Wrong valve direction** — pool/spa are swapped: flip `MODE_RELAY` in
  `app/config.py`, or re-order `RELAY_PINS` in `.env`.
