"""FastAPI application factory with lifespan, RLS DB pool, ChromaDB, ModelRouter, and CORS."""
from __future__ import annotations

from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from uuid import uuid4

import structlog
from fastapi import FastAPI, Request, Response
from fastapi.middleware.cors import CORSMiddleware

from app.api.v1.health import router as health_router
from app.api.v1.router import api_v1_router
from app.core.config import Settings, get_settings
from app.core.database import DatabaseManager
from app.core.errors import register_exception_handlers
from app.core.llm_router import ModelRouter
from app.core.logging import configure_logging, get_logger
from app.core.vault import SecretVaultService
from app.vector.chroma_adapter import ChromaVectorStoreAdapter


def create_app(settings_override: Settings | None = None) -> FastAPI:
    settings = settings_override or get_settings()
    configure_logging(settings.log_level)
    logger = get_logger("app.main")

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        app.state.settings = settings
        app.state.db = DatabaseManager(settings)
        app.state.vault = SecretVaultService(settings)
        app.state.vector_store = ChromaVectorStoreAdapter(settings)
        app.state.llm_router = ModelRouter(settings)

        await app.state.db.connect()
        logger.info(
            "app_started",
            env=settings.app_env,
            llm_provider=settings.llm_provider,
            ml_execution_mode=settings.ml_execution_mode,
        )
        try:
            yield
        finally:
            await app.state.vector_store.aclose()
            await app.state.llm_router.aclose()
            await app.state.db.disconnect()
            logger.info("app_stopped")

    app = FastAPI(
        title="Unified Customer Intelligence & VoC Platform (Chattermill Clone)",
        version="0.1.0",
        lifespan=lifespan,
    )

    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origin_list,
        allow_credentials=True,
        allow_methods=["*"],
        allow_headers=["*"],
        expose_headers=[
            "X-Request-Id",
            "X-RateLimit-Limit",
            "X-RateLimit-Remaining",
            "X-RateLimit-Reset",
            "X-Quota-Used",
            "X-Quota-Limit",
            "X-Lookback-Clamped",
        ],
    )

    @app.middleware("http")
    async def request_id_middleware(request: Request, call_next) -> Response:  # type: ignore[no-untyped-def]
        req_id = request.headers.get("X-Request-Id") or str(uuid4())
        request.state.request_id = req_id
        structlog.contextvars.clear_contextvars()
        structlog.contextvars.bind_contextvars(request_id=req_id)
        response: Response = await call_next(request)
        response.headers["X-Request-Id"] = req_id
        return response

    register_exception_handlers(app)
    app.include_router(health_router)
    app.include_router(api_v1_router)
    return app


app = create_app()
