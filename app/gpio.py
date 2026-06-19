"""GPIO backend selection.

Real wiringOP (`wiringpi`) on the Orange Pi RV2, or an in-memory mock for local
development. Selected by the ``GPIO_MOCK`` flag (see config). ValveController
imports ``wiringpi`` from here so the rest of the code is backend-agnostic.
"""

from __future__ import annotations

from app.config import GPIO_MOCK

if GPIO_MOCK:
    from app.gpio_mock import wiringpi
else:  # pragma: no cover - requires wiringOP-Python on the Orange Pi
    import wiringpi

__all__ = ["wiringpi"]
