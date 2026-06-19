"""Hardware and behaviour configuration for the valve controller.

Everything that depends on how the relays and Jandy actuators are physically
wired lives here, so the control logic in ``valves.py`` stays generic. Tune
these values to your installation.
"""

from __future__ import annotations

# --- GPIO pin assignments (BCM numbering) ----------------------------------
#
# Two Jandy JVA-2444 valves, each driven by two relays: one relay pulses the
# actuator toward the "open" position, the other toward "close". Four relays
# on pins [2, 3, 4, 17].
VALVE_PINS: dict[str, dict[str, int]] = {
    "valve_a": {"open": 2, "close": 3},
    "valve_b": {"open": 4, "close": 17},
}

# Flat list of every relay pin, for setup/teardown and bulk de-energising.
ALL_PINS: list[int] = [
    pin for relays in VALVE_PINS.values() for pin in relays.values()
]

# --- Relay logic level ------------------------------------------------------
#
# Most relay HAT/board modules are ACTIVE-LOW: driving the GPIO LOW energises
# the relay coil. Set to False if your board energises on GPIO HIGH.
RELAY_ACTIVE_LOW: bool = True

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
# (measure it, then add a safety margin).
TRAVEL_TIME_SECONDS: float = 30.0

# Mode the controller assumes the valves are in at startup. The actuators have
# no feedback, so this is a best guess until the first commanded move.
DEFAULT_MODE: str = "pool"

# --- Server -----------------------------------------------------------------
HOST: str = "0.0.0.0"
PORT: int = 8080
