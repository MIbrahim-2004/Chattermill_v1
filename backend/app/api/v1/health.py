"""Unauthenticated liveness and readiness health probe endpoints."""
from __future__ import annotations

from fastapi import APIRouter, Request
from fastapi.responses import JSONResponse
from pydantic import BaseModel

router = APIRouter(tags=["health"])


class LivenessResponse(BaseModel):
    status: str
    service: str


class ReadinessResponse(BaseModel):
    status: str
    postgres: str
    chromadb: str
    llm_provider: str
    ml_execution_mode: str


@router.get("/health/live", response_model=LivenessResponse)
async def health_live() -> LivenessResponse:
    return LivenessResponse(status="ok", service="chattermill-api")


@router.get("/health/ready", response_model=ReadinessResponse)
async def health_ready(request: Request) -> JSONResponse:
    db = request.app.state.db
    vector_store = request.app.state.vector_store
    settings = request.app.state.settings

    pg_ok = False
    chroma_ok = False
    try:
        pg_ok = await db.health_check()
    except Exception:
        pg_ok = False

    try:
        chroma_ok = await vector_store.heartbeat()
    except Exception:
        chroma_ok = False

    all_ok = pg_ok and chroma_ok
    payload = ReadinessResponse(
        status="ready" if all_ok else "degraded",
        postgres="ok" if pg_ok else "error",
        chromadb="ok" if chroma_ok else "error",
        llm_provider=settings.llm_provider,
        ml_execution_mode=settings.ml_execution_mode,
    )
    return JSONResponse(
        status_code=200 if all_ok else 503,
        content=payload.model_dump(mode="json"),
    )
