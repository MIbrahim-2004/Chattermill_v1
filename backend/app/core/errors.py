"""Canonical API error codes, ErrorResponse envelope, and FastAPI exception handlers."""
from __future__ import annotations

from enum import StrEnum
from typing import Any
from uuid import uuid4

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from pydantic import BaseModel


class ErrorCode(StrEnum):
    UNAUTHORIZED = "UNAUTHORIZED"
    MFA_REQUIRED = "MFA_REQUIRED"
    PERMISSION_DENIED = "PERMISSION_DENIED"
    PLAN_UPGRADE_REQUIRED = "PLAN_UPGRADE_REQUIRED"
    SEAT_LIMIT_REACHED = "SEAT_LIMIT_REACHED"
    SOURCE_LIMIT_REACHED = "SOURCE_LIMIT_REACHED"
    MONTHLY_QUOTA_EXCEEDED = "MONTHLY_QUOTA_EXCEEDED"
    NOT_FOUND = "NOT_FOUND"
    CONFLICT = "CONFLICT"
    VALIDATION_ERROR = "VALIDATION_ERROR"
    SINGLE_DATA_TYPE_REQUIRED = "SINGLE_DATA_TYPE_REQUIRED"
    OBSERVATION_MIN_ONE_THEME_REQUIRED = "OBSERVATION_MIN_ONE_THEME_REQUIRED"
    MERGE_CONFIRMATION_REQUIRED = "MERGE_CONFIRMATION_REQUIRED"
    RATE_LIMIT_EXCEEDED = "RATE_LIMIT_EXCEEDED"
    INTERNAL_ERROR = "INTERNAL_ERROR"


class ErrorResponse(BaseModel):
    error_code: ErrorCode
    message: str
    details: dict[str, Any] | None = None
    request_id: str


class AppError(Exception):
    def __init__(
        self,
        error_code: ErrorCode,
        message: str,
        status_code: int = 400,
        details: dict[str, Any] | None = None,
    ) -> None:
        super().__init__(message)
        self.error_code = error_code
        self.message = message
        self.status_code = status_code
        self.details = details


def _get_request_id(request: Request) -> str:
    return getattr(request.state, "request_id", None) or str(uuid4())


def register_exception_handlers(app: FastAPI) -> None:
    @app.exception_handler(AppError)
    async def handle_app_error(request: Request, exc: AppError) -> JSONResponse:
        req_id = _get_request_id(request)
        payload = ErrorResponse(
            error_code=exc.error_code,
            message=exc.message,
            details=exc.details,
            request_id=req_id,
        )
        return JSONResponse(
            status_code=exc.status_code,
            content=payload.model_dump(mode="json"),
            headers={"X-Request-Id": req_id},
        )

    @app.exception_handler(RequestValidationError)
    async def handle_validation_error(
        request: Request,
        exc: RequestValidationError,
    ) -> JSONResponse:
        req_id = _get_request_id(request)
        payload = ErrorResponse(
            error_code=ErrorCode.VALIDATION_ERROR,
            message="Request validation failed.",
            details={"errors": exc.errors()},
            request_id=req_id,
        )
        return JSONResponse(
            status_code=422,
            content=payload.model_dump(mode="json"),
            headers={"X-Request-Id": req_id},
        )

    @app.exception_handler(Exception)
    async def handle_unexpected_error(request: Request, exc: Exception) -> JSONResponse:
        from app.core.logging import get_logger

        req_id = _get_request_id(request)
        get_logger("app.errors").exception(
            "unhandled_exception",
            request_id=req_id,
            error_type=type(exc).__name__,
        )
        payload = ErrorResponse(
            error_code=ErrorCode.INTERNAL_ERROR,
            message="An internal server error occurred.",
            details=None,
            request_id=req_id,
        )
        return JSONResponse(
            status_code=500,
            content=payload.model_dump(mode="json"),
            headers={"X-Request-Id": req_id},
        )
