"""Structured JSON logging with automated PII and credential scrubbing."""
from __future__ import annotations

import logging
import re
from typing import Any

import structlog

_SENSITIVE_KEY_NAMES = frozenset(
    {
        "password",
        "passcode",
        "secret",
        "api_key",
        "apikey",
        "token",
        "access_token",
        "refresh_token",
        "authorization",
        "database_url",
        "supabase_secret_key",
        "gemini_api_key",
        "x-project-key",
        "x-share-passcode",
    }
)

_SCRUB_PATTERNS: tuple[tuple[re.Pattern[str], str], ...] = (
    (re.compile(r"(?i)\b(Bearer\s+)[A-Za-z0-9._\-~+/]+=*"), r"\1[REDACTED_TOKEN]"),
    (re.compile(r"\b(?:cm_live|cm_mcp)_[A-Za-z0-9_\-]{8,}\b"), "[REDACTED_API_KEY]"),
    (re.compile(r"\bsb_(?:secret|publishable)_[A-Za-z0-9_\-]{8,}\b"), "[REDACTED_SB_KEY]"),
    (re.compile(r"\bAIza[0-9A-Za-z_\-]{20,}\b"), "[REDACTED_GEMINI_KEY]"),
    (re.compile(r"postgres(?:ql)?://[^@\s]+@"), "postgresql://[REDACTED_CREDENTIALS]@"),
    (re.compile(r"\b[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}\b"), "[REDACTED_EMAIL]"),
    (re.compile(r"\b(?!000|666|9\d{2})\d{3}-(?!00)\d{2}-(?!0000)\d{4}\b"), "[REDACTED_SSN]"),
    (re.compile(r"\b(?:\d[ -]*?){13,19}\b"), "[REDACTED_CARD]"),
)


def scrub_text(value: str) -> str:
    scrubbed = value
    for pattern, replacement in _SCRUB_PATTERNS:
        scrubbed = pattern.sub(replacement, scrubbed)
    return scrubbed


def _scrub_value(value: Any, key: str | None = None) -> Any:
    if key and key.lower() in _SENSITIVE_KEY_NAMES:
        return "[REDACTED_SECRET]"
    if isinstance(value, str):
        return scrub_text(value)
    if isinstance(value, dict):
        return {k: _scrub_value(v, str(k)) for k, v in value.items()}
    if isinstance(value, list):
        return [_scrub_value(item) for item in value]
    if isinstance(value, tuple):
        return tuple(_scrub_value(item) for item in value)
    return value


def pii_and_secret_scrubber(
    _logger: Any,
    _method_name: str,
    event_dict: dict[str, Any],
) -> dict[str, Any]:
    return {k: _scrub_value(v, k) for k, v in event_dict.items()}


def configure_logging(log_level: str = "INFO") -> None:
    level = getattr(logging, log_level.upper(), logging.INFO)
    logging.basicConfig(level=level, format="%(message)s")

    structlog.configure(
        processors=[
            structlog.contextvars.merge_contextvars,
            structlog.processors.add_log_level,
            structlog.processors.TimeStamper(fmt="iso", utc=True),
            pii_and_secret_scrubber,
            structlog.processors.StackInfoRenderer(),
            structlog.processors.format_exc_info,
            structlog.processors.JSONRenderer(),
        ],
        wrapper_class=structlog.make_filtering_bound_logger(level),
        context_class=dict,
        logger_factory=structlog.PrintLoggerFactory(),
        cache_logger_on_first_use=True,
    )


def get_logger(name: str = "chattermill") -> structlog.stdlib.BoundLogger:
    return structlog.get_logger(name)
