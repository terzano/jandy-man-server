"""In-memory GPIO backend for local development without hardware.

Stands in for the subset of the wiringOP-Python (`wiringpi`) API used by
``ValveController``. It touches no hardware — it just records pin levels and
logs each call, so the FastAPI app boots and the endpoints work on any machine.
"""

from __future__ import annotations

from loguru import logger


class _MockWiringPi:
    """Drop-in stand-in for the `wiringpi` functions ValveController calls."""

    def __init__(self) -> None:
        self.levels: dict[int, int] = {}

    def wiringPiSetupGpio(self) -> int:
        logger.warning("[GPIO MOCK] wiringPiSetupGpio() — no real hardware")
        return 0

    def pinMode(self, pin: int, mode: int) -> None:
        logger.debug("[GPIO MOCK] pinMode(pin={}, mode={})", pin, mode)

    def digitalWrite(self, pin: int, value: int) -> None:
        self.levels[pin] = value
        logger.info("[GPIO MOCK] digitalWrite(pin={}, value={})", pin, value)


# Module-level singleton mirroring how the real `wiringpi` module is imported.
wiringpi = _MockWiringPi()
