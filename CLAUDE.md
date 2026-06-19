# CLAUDE.md — jandy-man-server (Orange Pi RV2 valve server)

HTTP server that switches a pool between **pool** and **spa** mode by actuating
two Jandy JVA-2444 valves through four relays. Device side of the
[`jandy_man`](../jandy-man) Home Assistant integration. Python 3.12, `uv`.

## Hardware

- 2 Jandy JVA-2444 valve actuators; 4 relays — two per valve (one drives
  **open**, one **close**).
- Runs on an **Orange Pi RV2** (RISC-V). GPIO via **`OPi.GPIO`** (not RPi.GPIO).
- **Relay pins come from `.env`** (`RELAY_PINS`), comma-separated, ordered
  `valve_a open, valve_a close, valve_b open, valve_b close` (default `2,3,4,17`).
  Copy `.env.example` → `.env`. `.env` is gitignored.
- `OPi.GPIO` pin numbering differs from RPi.GPIO's BCM scheme — confirm the
  correct `setmode`/pin mapping for the RV2 header before wiring up.

## Architecture decisions

- **Async event-loop pattern** (FastAPI + uvicorn). A mode change energises the
  direction relays on both valves, `await asyncio.sleep(TRAVEL_TIME_SECONDS)`
  (non-blocking), then de-energises and records the new mode.
- **Timer-based `moving`.** The JVA-2444 has no position feedback, so movement
  is timed. `TRAVEL_TIME_SECONDS` (in `app/config.py`) MUST be measured against
  the real actuator and tuned.
- **The server owns hardware truth:** `moving` is `true` during travel; the
  committed `mode` updates only when travel completes. Concurrent moves → `409`.
- GPIO is set up / torn down via the FastAPI `lifespan`.
- **API contract** (shared with the integration):
  - `GET /status` → `{"mode": "pool"|"spa", "moving": bool}`
  - `POST /mode` `{"mode": "pool"|"spa"}` → `202`
- Layout: `app/main.py` (FastAPI app + routes + lifespan), `app/valves.py`
  (`ValveController`), `app/models.py` (Pydantic schemas), `app/config.py`
  (hardware/timing constants + `.env` loading).

## Conventions

- **Commits:** Conventional Commits (`feat:`, `fix:`, `chore:`, `refactor:`,
  `test:`, `docs:`, scoped where useful). Keep the `Co-Authored-By` trailer.
- **Branching:** Git Flow — `main` = production, `develop` = integration,
  `feature/*` off `develop` merged back with `--no-ff`, tag releases on `main`.
- **Imports: ABSOLUTE.** `from app.config import ...`, `from app.models import ...`
  — never relative (`from . import ...`). Run from the repo root so `app`
  resolves. (The HA integration repo uses relative imports per HA convention.)

## Running (on the Pi)

```bash
uv sync
uv run python -m app.main          # or: uv run uvicorn app.main:app --host 0.0.0.0 --port 8080
```

`OPi.GPIO` is gated to RISC-V in `pyproject.toml`, so `uv sync` works on a dev
machine but only installs the GPIO lib on the board.
