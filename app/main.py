"""FastAPI application exposing the valve control API.

Endpoints (the contract shared with the Home Assistant integration):
    GET  /status -> {"mode": "pool"|"spa", "moving": bool}
    POST /mode   {"mode": "pool"|"spa"} -> 202 Accepted
"""

from __future__ import annotations

from contextlib import asynccontextmanager
from collections.abc import AsyncIterator

import uvicorn
from fastapi import FastAPI, HTTPException, status
from loguru import logger

from app import config
from app.models import ModeRequest, StatusResponse
from app.valves import ValveBusyError, ValveController

controller = ValveController()


@asynccontextmanager
async def lifespan(app: FastAPI) -> AsyncIterator[None]:
    """Set up and tear down GPIO around the server's lifetime."""
    logger.info("Starting Jandy valve controller server")
    controller.setup()
    try:
        yield
    finally:
        controller.cleanup()
        logger.info("Jandy valve controller server stopped")


app = FastAPI(title="Jandy Pool/Spa Valve Controller", lifespan=lifespan)


@app.get("/status", response_model=StatusResponse)
async def get_status() -> StatusResponse:
    """Report the current mode and whether the valves are moving."""
    return controller.status()


@app.post("/mode", status_code=status.HTTP_202_ACCEPTED)
async def set_mode(request: ModeRequest) -> dict[str, str]:
    """Command a switch to pool or spa mode. Returns once movement has started."""
    try:
        await controller.set_mode(request.mode)
    except ValveBusyError as err:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT, detail=str(err)
        ) from err
    return {"mode": request.mode.value}


def main() -> None:
    """Run the server with uvicorn (entry point for `python -m app.main`)."""
    uvicorn.run(app, host=config.HOST, port=config.PORT)


if __name__ == "__main__":
    main()
