"""Shared pytest fixtures and Supabase Admin ephemeral user helpers."""
from __future__ import annotations

from collections.abc import AsyncIterator
from uuid import UUID

import httpx
import pytest
import pytest_asyncio
from app.core.config import Settings, get_settings
from app.core.database import DatabaseManager
from app.vector.chroma_adapter import ChromaVectorStoreAdapter


@pytest.fixture(scope="session")
def settings() -> Settings:
    return get_settings()


@pytest_asyncio.fixture(scope="session")
async def db(settings: Settings) -> AsyncIterator[DatabaseManager]:
    manager = DatabaseManager(settings)
    await manager.connect()
    try:
        yield manager
    finally:
        await manager.disconnect()


@pytest_asyncio.fixture(scope="session")
async def vector_store(settings: Settings) -> AsyncIterator[ChromaVectorStoreAdapter]:
    adapter = ChromaVectorStoreAdapter(settings)
    try:
        yield adapter
    finally:
        await adapter.aclose()


async def create_ephemeral_auth_user(settings: Settings, email: str, password: str) -> UUID:
    """Create a temporary user in Supabase Auth via Admin API (must be deleted in finally)."""
    url = f"{settings.next_public_supabase_url.rstrip('/')}/auth/v1/admin/users"
    secret = settings.supabase_secret_key.get_secret_value()
    headers = {
        "apikey": secret,
        "Authorization": f"Bearer {secret}",
        "Content-Type": "application/json",
    }
    async with httpx.AsyncClient(timeout=20.0) as client:
        resp = await client.post(
            url,
            headers=headers,
            json={
                "email": email,
                "password": password,
                "email_confirm": True,
            },
        )
        resp.raise_for_status()
        data = resp.json()
        return UUID(data["id"])


async def delete_ephemeral_auth_user(settings: Settings, user_id: UUID) -> None:
    """Hard-delete an ephemeral test user from Supabase Auth."""
    url = f"{settings.next_public_supabase_url.rstrip('/')}/auth/v1/admin/users/{user_id}"
    secret = settings.supabase_secret_key.get_secret_value()
    headers = {
        "apikey": secret,
        "Authorization": f"Bearer {secret}",
    }
    async with httpx.AsyncClient(timeout=20.0) as client:
        resp = await client.delete(url, headers=headers)
        if resp.status_code not in (200, 204, 404):
            resp.raise_for_status()
