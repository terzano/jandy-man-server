# Jandy Pool/Spa Valve Server

Orange Pi RV2 HTTP server that switches a pool between **pool** and **spa**
mode by actuating two Jandy JVA-2444 valves through four relays. It is the
device side of the [`jandy_man`](https://github.com/terzano/jandy-man) Home
Assistant integration.

## Hardware

- 2 Jandy JVA-2444 valve actuators.
- 4 relays — two per valve (one drives the actuator **open**, one **close**).
- GPIO via **wiringOP** (`import wiringpi`) — the Orange Pi fork of wiringPi.
  Pin numbers are the "GPIO" column of `gpio readall` (default `[2, 3, 4, 17]`,
  must be confirmed on the board).

Runtime settings are read from a `.env` file, so they're configurable without
touching code — copy `.env.example` to `.env` and edit:

```dotenv
# valve_a open, valve_a close, valve_b open, valve_b close
RELAY_PINS=2,3,4,17
RELAY_ACTIVE_LOW=true       # relay energises on GPIO LOW (most boards)
TRAVEL_TIME_SECONDS=30      # measure the real actuator and add margin
HOST=0.0.0.0
PORT=8080
```

The only wiring detail still in [`app/config.py`](app/config.py) is the
mode→direction mapping (`MODE_RELAY`) — flip it if a valve is plumbed the
opposite way. In particular, **measure the real full-travel time** and set
`TRAVEL_TIME_SECONDS`.

## API

| Method | Path | Body | Response |
|---|---|---|---|
| `GET` | `/status` | — | `200 {"mode": "pool"\|"spa", "moving": bool}` |
| `POST` | `/mode` | `{"mode": "pool"\|"spa"}` | `202` (movement started) / `409` if already moving |

The server owns all hardware truth: `moving` is `true` while the actuators are
travelling, and the committed `mode` updates only once travel completes.

## Run (on the Pi)

`wiringpi` (wiringOP-Python) must be installed first — `prod/install.sh` builds
it from source on the board (see [`prod/README.md`](prod/README.md)).

```bash
uv sync                 # installs FastAPI, uvicorn, loguru, python-dotenv
uv run python -m app.main
# or: uv run uvicorn app.main:app --host 0.0.0.0 --port 8080
```

For local development with hot-reload, on the Pi or any machine:

```bash
./dev.sh                # uv sync + uvicorn --reload, honouring HOST/PORT from .env
```

On a non-RISC-V host `dev.sh` auto-enables an in-memory **GPIO mock**
(`GPIO_MOCK=1`) that logs relay actions instead of touching hardware, so the app
boots and the API works without the board. On the Pi it uses the real wiringOP
GPIO.

## Architecture

- `app/main.py` — FastAPI app, lifespan (GPIO setup/cleanup), routes.
- `app/valves.py` — `ValveController`: async, timer-based actuation over GPIO.
- `app/gpio.py` — selects the GPIO backend: real wiringOP, or `app/gpio_mock.py`
  when `GPIO_MOCK` is set.
- `app/models.py` — Pydantic schemas (`Mode`, `StatusResponse`, `ModeRequest`).
- `app/config.py` — all hardware/timing constants (loaded from `.env`).

Mode changes run on the asyncio event loop: the controller energises the
direction relays, `await`s the travel time (non-blocking), then de-energises
and records the new mode. Concurrent moves are rejected with `409` while one is
in progress.
