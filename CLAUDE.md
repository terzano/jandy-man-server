# CLAUDE.md — jandy-man-server (Orange Pi RV2 valve server)

HTTP server that switches a pool between **pool** and **spa** mode by actuating
two Jandy JVA-2444 valves through four relays. Device side of the
[`jandy_man`](../jandy-man) Home Assistant integration. Python 3.12, `uv`.

Behavioral guidelines to reduce common LLM coding mistakes. Merge with project-specific instructions as needed.

**Tradeoff:** These guidelines bias toward caution over speed. For trivial tasks, use judgment.

# Behavioral Guidelines

## 1. Think Before Coding

**Don't assume. Don't hide confusion. Surface tradeoffs.**
-> New Feature / "build X": superpowers:brainstorming
-> Bug / error / test failure: superpowers:systematic-debugging
-> Multi-step / 3+ files: superpowers:writing-plans


Before implementing:
- State your assumptions explicitly. Make a reasonable call and document it; ask only when the choice is consequential or you are genuinely blocked.
- If multiple interpretations exist, present them - don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something critical is unclear and blocks progress, stop, name what's confusing, and ask.

## 2. Simplicity First

**Minimum code that solves the problem. Nothing speculative.**
-> Before commit, polish: code-simplifier
-> Dead code / unused exports: code-simplifier

- No features beyond what was asked.
- No abstractions for single-use code.
- No "flexibility" or "configurability" that wasn't requested.
- No error handling for impossible scenarios.
- If you write 200 lines and it could be 50, rewrite it.

Ask yourself: "Would a senior engineer say this is overcomplicated?" If yes, simplify.

## 3. Surgical Changes

**Touch only what you must. Clean up only your own mess.**

When editing existing code:
- Don't "improve" adjacent code, comments, or formatting.
- Don't refactor things that aren't broken.
- Match existing style, even if you'd do it differently.
- If you notice unrelated dead code, mention it - don't delete it.

When your changes create orphans:
- Remove imports/variables/functions that YOUR changes made unused.
- Don't remove pre-existing dead code unless asked.

The test: Every changed line should trace directly to the user's request.

## 4. Goal-Driven Execution

**Define success criteria. Loop until verified.**

Transform tasks into verifiable goals:
- "Add validation" → "Write tests for invalid inputs, then make them pass"
- "Fix the bug" → "Write a test that reproduces it, then make it pass"
- "Refactor X" → "Ensure tests pass before and after"

For multi-step tasks, state a brief plan:
```
1. [Step] → verify: [check]
2. [Step] → verify: [check]
3. [Step] → verify: [check]
```

Strong success criteria let you loop independently. Weak criteria ("make it work") require constant clarification.

## Hardware

- 2 Jandy JVA-2444 valve actuators; 4 relays — two per valve (one drives
  **open**, one **close**).
- Runs on an **Orange Pi RV2** (RISC-V). GPIO via **wiringOP** (`import wiringpi`,
  the Orange Pi fork of wiringPi) — NOT `OPi.GPIO` (which has no RV2 board map)
  and NOT `RPi.GPIO`. `wiringpi` is built from source on the board by
  `prod/install.sh`; it is not a PyPI/`uv` dependency.
- **Runtime settings come from `.env`** (gitignored; copy `.env.example`):
  `RELAY_PINS` (comma-separated, ordered `valve_a open, valve_a close,
  valve_b open, valve_b close`, default `2,3,4,17`), plus `RELAY_ACTIVE_LOW`,
  `TRAVEL_TIME_SECONDS`, `HOST`, and `PORT`.
- `valves.py` uses `wiringPiSetupGpio()`, so `RELAY_PINS` are the "GPIO" column
  of `gpio readall` — confirm the mapping on the RV2 header before wiring up.

## Architecture decisions

- **Async event-loop pattern** (FastAPI + uvicorn). A mode change energises the
  direction relays on both valves, `await asyncio.sleep(TRAVEL_TIME_SECONDS)`
  (non-blocking), then de-energises and records the new mode.
- **Timer-based `moving`.** The JVA-2444 has no position feedback, so movement
  is timed. `TRAVEL_TIME_SECONDS` (set in `.env`) MUST be measured against the
  real actuator and tuned.
- **The server owns hardware truth:** `moving` is `true` during travel; the
  committed `mode` updates only when travel completes. Concurrent moves → `409`.
- GPIO is set up / torn down via the FastAPI `lifespan`.
- **API contract** (shared with the integration):
  - `GET /status` → `{"mode": "pool"|"spa", "moving": bool}`
  - `POST /mode` `{"mode": "pool"|"spa"}` → `202`
- Layout: `app/main.py` (FastAPI app + routes + lifespan), `app/valves.py`
  (`ValveController`), `app/gpio.py` (backend selector → real wiringOP or
  `app/gpio_mock.py`), `app/models.py` (Pydantic schemas), `app/config.py`
  (hardware/timing constants + `.env` loading).
- **Local dev without hardware:** set `GPIO_MOCK=1` (`dev.sh` does this
  automatically on non-RISC-V hosts) to use the in-memory GPIO mock. `valves.py`
  imports `wiringpi` from `app.gpio`, never directly, so the backend swaps
  cleanly. Keep `GPIO_MOCK` false/unset in production.

## Conventions

- **Commits:** Conventional Commits (`feat:`, `fix:`, `chore:`, `refactor:`,
  `test:`, `docs:`, scoped where useful). Never use `Co-Authored-By` trailer.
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

`wiringpi` is not a `uv`/PyPI dependency — `prod/install.sh` builds wiringOP +
wiringOP-Python into the venv on the board. `uv sync` therefore works on a dev
machine, but `import wiringpi` (and thus running the app) only works on the Pi.

