"""Hardware and behaviour configuration for the valve controller.

Everything that depends on how the relays and Jandy actuators are physically
wired lives here, so the control logic in ``valves.py`` stays generic. Tune
these values to your installation.
"""

from __future__ import annotations

import os

from dotenv import load_dotenv

# Load variables from a .env file in the working directory, if present.
load_dotenv()


def _parse_pins(raw: str) -> list[int]:
    """Parse a comma-separated pin list (e.g. "2,3,4,17") into ints."""
    return [int(part.strip()) for part in raw.split(",") if part.strip()]


def _parse_bool(raw: str) -> bool:
    """Parse a truthy env string ("true"/"1"/"yes"/"on") into a bool."""
    return raw.strip().lower() in {"1", "true", "yes", "on"}


# --- GPIO pin assignments (wiringOP GPIO numbering) ------------------------
#
# The four relay pins are read from the RELAY_PINS environment variable (see
# .env / .env.example), comma-separated in this exact order:
#     valve_a open, valve_a close, valve_b open, valve_b close
# Two Jandy JVA-2444 valves, each driven by two relays: one pulses the actuator
# toward "open", the other toward "close".
# Numbers are the "GPIO" column of `gpio readall` (wiringPiSetupGpio mode) —
# confirm them on the board.
RELAY_PINS: list[int] = _parse_pins(os.getenv("RELAY_PINS", "2,3,4,17"))

if len(RELAY_PINS) != 4:
    raise ValueError(
        "RELAY_PINS must list exactly 4 pins "
        "(valve_a open, valve_a close, valve_b open, valve_b close); "
        f"got {RELAY_PINS!r}"
    )

_a_open, _a_close, _b_open, _b_close = RELAY_PINS

VALVE_PINS: dict[str, dict[str, int]] = {
    "valve_a": {"open": _a_open, "close": _a_close},
    "valve_b": {"open": _b_open, "close": _b_close},
}

# Flat list of every relay pin, for setup/teardown and bulk de-energising.
ALL_PINS: list[int] = list(RELAY_PINS)

# --- Relay logic level ------------------------------------------------------
#
# Most relay HAT/board modules are ACTIVE-LOW: driving the GPIO LOW energises
# the relay coil. Set RELAY_ACTIVE_LOW=false in .env if your board energises on
# GPIO HIGH.
RELAY_ACTIVE_LOW: bool = _parse_bool(os.getenv("RELAY_ACTIVE_LOW", "true"))

# --- Mode -> actuator direction --------------------------------------------
#
# Which relay ("open" or "close") to drive on BOTH valves for each mode.
# Pool = valves in their "close"/normal position; Spa = "open"/diverted.
# Flip these if a valve is plumbed the opposite way.
MODE_RELAY: dict[str, str] = {
    "pool": "close",
    "spa": "open",
}

# --- Timing -----------------------------------------------------------------
#
# The JVA-2444 has no position feedback, so movement is timed: energise the
# direction relay, wait this long for the actuator to complete its travel,
# then de-energise. MUST be tuned to the real actuator's full-travel time
# (measure it, then add a safety margin). Set TRAVEL_TIME_SECONDS in .env.
TRAVEL_TIME_SECONDS: float = float(os.getenv("TRAVEL_TIME_SECONDS", "30"))

# Mode the controller assumes the valves are in at startup. The actuators have
# no feedback, so this is a best guess until the first commanded move.
DEFAULT_MODE: str = "pool"

# --- Server -----------------------------------------------------------------
HOST: str = os.getenv("HOST", "0.0.0.0")
PORT: int = int(os.getenv("PORT", "8080"))

# --- Development ------------------------------------------------------------
#
# When true, GPIO calls go to an in-memory mock instead of wiringOP, so the app
# runs on a machine without the hardware. Keep false on the Orange Pi. dev.sh
# auto-enables it on non-RISC-V hosts.
GPIO_MOCK: bool = _parse_bool(os.getenv("GPIO_MOCK", "false"))
