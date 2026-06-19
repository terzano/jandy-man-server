"""Async valve controller driving the Jandy actuators over GPIO relays.

The controller owns all hardware truth. A mode change energises the correct
direction relay on both valves, waits the configured travel time on the
asyncio event loop (non-blocking), then de-energises and records the new mode.
``moving`` is True for the duration of that travel.
"""

from __future__ import annotations

import asyncio

import OPi.GPIO as GPIO
from loguru import logger

from app import config
from app.models import Mode, StatusResponse


class ValveBusyError(RuntimeError):
    """Raised when a mode change is requested while the valves are moving."""


class ValveController:
    """Drives two Jandy valves between pool and spa positions."""

    def __init__(self) -> None:
        self._mode = Mode(config.DEFAULT_MODE)
        self._moving = False
        self._move_task: asyncio.Task[None] | None = None
        # Resolve the active/idle GPIO levels once from the board polarity.
        self._active_level = GPIO.LOW if config.RELAY_ACTIVE_LOW else GPIO.HIGH
        self._idle_level = GPIO.HIGH if config.RELAY_ACTIVE_LOW else GPIO.LOW

    # --- lifecycle ----------------------------------------------------------

    def setup(self) -> None:
        """Initialise GPIO and park every relay in its idle (de-energised) state."""
        GPIO.setmode(GPIO.BCM)
        GPIO.setwarnings(False)
        for pin in config.ALL_PINS:
            GPIO.setup(pin, GPIO.OUT, initial=self._idle_level)
        logger.info("GPIO initialised on pins {}", config.ALL_PINS)

    def cleanup(self) -> None:
        """De-energise all relays and release GPIO resources."""
        for pin in config.ALL_PINS:
            GPIO.output(pin, self._idle_level)
        GPIO.cleanup()
        logger.info("GPIO cleaned up")

    # --- queries ------------------------------------------------------------

    def status(self) -> StatusResponse:
        """Return the current committed mode and whether the valves are moving."""
        return StatusResponse(mode=self._mode, moving=self._moving)

    # --- commands -----------------------------------------------------------

    async def set_mode(self, mode: Mode) -> None:
        """Begin moving the valves to ``mode``.

        Returns as soon as the move has started; ``moving`` stays True until the
        travel time elapses. Raises :class:`ValveBusyError` if a move is already
        in progress. A no-op if the valves are already in the requested mode.
        """
        if self._moving:
            raise ValveBusyError("Valves are currently moving")
        if mode == self._mode:
            logger.info("Already in mode {}, no movement needed", mode.value)
            return

        # Set the flag synchronously so an immediate GET /status reports moving.
        self._moving = True
        self._move_task = asyncio.create_task(self._drive(mode))

    async def _drive(self, mode: Mode) -> None:
        """Energise the direction relays, wait for travel, then settle."""
        relay = config.MODE_RELAY[mode.value]
        try:
            logger.info("Driving valves to {} via '{}' relays", mode.value, relay)
            for valve, pins in config.VALVE_PINS.items():
                GPIO.output(pins[relay], self._active_level)
                logger.debug("{}: energised {} relay (pin {})", valve, relay, pins[relay])
            await asyncio.sleep(config.TRAVEL_TIME_SECONDS)
        except asyncio.CancelledError:
            logger.warning("Move to {} cancelled", mode.value)
            raise
        finally:
            for pin in config.ALL_PINS:
                GPIO.output(pin, self._idle_level)
            self._mode = mode
            self._moving = False
            logger.info("Valves settled at {}", mode.value)
