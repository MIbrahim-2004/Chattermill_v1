"""Async Supabase PostgreSQL pool, RLS tenant_transaction helper, and L1 cache invalidator."""
from __future__ import annotations

import asyncio
from collections.abc import AsyncIterator, Sequence
from contextlib import asynccontextmanager, suppress
from typing import Any, Literal
from uuid import UUID

import asyncpg
from cachetools import TTLCache

from app.core.config import Settings
from app.core.logging import get_logger

logger = get_logger("app.database")

DbRole = Literal["app_authenticated", "app_worker"]


class OrgL1Cache:
    """In-process bounded TTL cache partitioned by org_id + monotonic invalidation version."""

    def __init__(self, maxsize: int = 2048, ttl: int = 120) -> None:
        self._cache: TTLCache[str, Any] = TTLCache(maxsize=maxsize, ttl=ttl)
        self._org_versions: dict[str, int] = {}

    def get_version(self, org_id: UUID | str) -> int:
        return self._org_versions.get(str(org_id), 0)

    def bump_org_version(self, org_id: UUID | str) -> int:
        key = str(org_id)
        new_ver = self._org_versions.get(key, 0) + 1
        self._org_versions[key] = new_ver
        return new_ver

    def make_key(self, org_id: UUID | str, cache_key: str) -> str:
        return f"{org_id}:v{self.get_version(org_id)}:{cache_key}"

    def get(self, org_id: UUID | str, cache_key: str) -> Any | None:
        return self._cache.get(self.make_key(org_id, cache_key))

    def set(self, org_id: UUID | str, cache_key: str, value: Any) -> None:
        self._cache[self.make_key(org_id, cache_key)] = value


class DatabaseManager:
    """Manages asyncpg pool (PgBouncer-safe) and RLS-enforced tenant transactions."""

    def __init__(self, settings: Settings) -> None:
        self._settings = settings
        self._pool: asyncpg.Pool | None = None
        self._listen_conn: asyncpg.Connection | None = None
        self._listen_task: asyncio.Task[None] | None = None
        self.l1_cache = OrgL1Cache()

    @property
    def pool(self) -> asyncpg.Pool:
        if self._pool is None:
            raise RuntimeError("DatabaseManager pool is not initialized.")
        return self._pool

    async def connect(self) -> None:
        dsn = self._settings.database_url.get_secret_value()
        # statement_cache_size=0 is mandatory for Supabase PgBouncer transaction pooler compatibility
        self._pool = await asyncpg.create_pool(
            dsn=dsn,
            min_size=self._settings.db_pool_min_size,
            max_size=self._settings.db_pool_max_size,
            statement_cache_size=0,
            command_timeout=30.0,
        )
        logger.info(
            "database_pool_connected",
            is_transaction_pooler=self._settings.is_transaction_pooler,
            min_size=self._settings.db_pool_min_size,
            max_size=self._settings.db_pool_max_size,
        )
        await self._start_cache_invalidation_listener()

    async def _start_cache_invalidation_listener(self) -> None:
        if self._settings.is_transaction_pooler:
            logger.warning(
                "pg_listen_disabled_transaction_pooler",
                reason="Supabase transaction pooler (port 6543) does not support persistent LISTEN/NOTIFY; falling back to bounded TTL L1 cache.",
            )
            return

        try:
            self._listen_conn = await asyncpg.connect(
                dsn=self._settings.database_url.get_secret_value(),
                statement_cache_size=0,
            )
            await self._listen_conn.add_listener(
                "org_cache_invalidate",
                self._on_org_cache_invalidate,
            )
            logger.info("pg_listen_started", channel="org_cache_invalidate")
        except Exception as exc:
            logger.warning(
                "pg_listen_init_failed",
                error=str(exc),
                fallback="bounded_ttl_l1_cache",
            )
            self._listen_conn = None

    def _on_org_cache_invalidate(
        self,
        _connection: asyncpg.Connection,
        _pid: int,
        _channel: str,
        payload: str,
    ) -> None:
        org_id = payload.strip()
        if org_id:
            ver = self.l1_cache.bump_org_version(org_id)
            logger.info("org_cache_invalidated", organization_id=org_id, version=ver)

    async def disconnect(self) -> None:
        if self._listen_conn is not None:
            with suppress(Exception):
                await self._listen_conn.close()
            self._listen_conn = None
        if self._pool is not None:
            await self._pool.close()
            self._pool = None
            logger.info("database_pool_closed")

    async def health_check(self) -> bool:
        async with self.pool.acquire() as conn:
            result = await conn.fetchval("SELECT 1")
            return result == 1

    @asynccontextmanager
    async def admin_connection(self) -> AsyncIterator[asyncpg.Connection]:
        """Acquire a connection under the connecting migration/admin role (system checks only)."""
        async with self.pool.acquire() as conn:
            yield conn

    @asynccontextmanager
    async def tenant_transaction(
        self,
        org_id: UUID | str,
        user_id: UUID | str | None = None,
        allowed_source_ids: Sequence[UUID | str] | None = None,
        db_role: DbRole = "app_authenticated",
        read_only: bool = False,
    ) -> AsyncIterator[asyncpg.Connection]:
        """
        Execute strictly inside a transaction with SET LOCAL ROLE + session RLS context.
        Guarantees zero cross-tenant bleed even on pooled PgBouncer connections.
        """
        if db_role not in ("app_authenticated", "app_worker"):
            raise ValueError(f"Unsupported RLS role: {db_role}")

        async with self.pool.acquire() as conn, conn.transaction(readonly=read_only):
            await conn.execute(f"SET LOCAL ROLE {db_role}")
            await conn.execute(
                "SELECT set_config('app.current_org_id', $1, true)",
                str(org_id),
            )
            await conn.execute(
                "SELECT set_config('app.current_user_id', $1, true)",
                str(user_id) if user_id is not None else "",
            )
            sources_csv = (
                ",".join(str(sid) for sid in allowed_source_ids)
                if allowed_source_ids is not None
                else ""
            )
            await conn.execute(
                "SELECT set_config('app.allowed_source_ids', $1, true)",
                sources_csv,
            )
            yield conn
