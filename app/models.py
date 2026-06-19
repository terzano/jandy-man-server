"""API request/response schemas, shared with the Home Assistant integration."""

from __future__ import annotations

from enum import Enum

from pydantic import BaseModel


class Mode(str, Enum):
    """The two operating modes of the pool/spa system."""

    pool = "pool"
    spa = "spa"


class StatusResponse(BaseModel):
    """Body of ``GET /status``.

    ``mode`` is the committed/target mode; ``moving`` is True while the valve
    actuators are physically travelling.
    """

    mode: Mode
    moving: bool


class ModeRequest(BaseModel):
    """Body of ``POST /mode``."""

    mode: Mode
