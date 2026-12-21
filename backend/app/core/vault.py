"""SecretVaultService wrapping Supabase Vault with pgcrypto symmetric encryption fallback."""
from __future__ import annotations

import hashlib
import json
from typing import Any
from uuid import UUID, uuid4

import asyncpg

from app.core.config import Settings
from app.core.logging import get_logger

logger = get_logger("app.vault")


class SecretVaultService:
    """
    Encrypts & retrieves connector OAuth tokens, webhook secrets, and reversible PII values.
    Uses Supabase Vault (`vault.create_secret` / `vault.decrypted_secrets`) when permitted,
    falling back transparently to PostgreSQL `pgcrypto` AES-256 (`pgp_sym_encrypt/decrypt`)
    if the hosted DB role has restricted Vault permissions.
    """

    def __init__(self, settings: Settings) -> None:
        # Derive an isolated 256-bit key for pgcrypto fallback from SUPABASE_SECRET_KEY
        raw_secret = settings.supabase_secret_key.get_secret_value().encode("utf-8")
        self._fallback_key = hashlib.sha256(b"chattermill-pgcrypto-vault-v1:" + raw_secret).hexdigest()

    async def store_secret(
        self,
        conn: asyncpg.Connection,
        secret_value: str | dict[str, Any],
        name: str,
        description: str = "",
    ) -> UUID:
        plaintext = (
            json.dumps(secret_value, separators=(",", ":"))
            if isinstance(secret_value, dict)
            else secret_value
        )
        try:
            async with conn.transaction():
                secret_id = await conn.fetchval(
                    "SELECT vault.create_secret($1, $2, $3)",
                    plaintext,
                    name,
                    description,
                )
                return UUID(str(secret_id))
        except Exception as exc:
            logger.warning(
                "supabase_vault_unavailable_using_pgcrypto_fallback",
                reason=type(exc).__name__,
            )
            return await self._store_pgcrypto_fallback(conn, plaintext, name, description)

    async def read_secret(
        self,
        conn: asyncpg.Connection,
        secret_id: UUID,
    ) -> str | None:
        try:
            async with conn.transaction():
                val = await conn.fetchval(
                    "SELECT decrypted_secret FROM vault.decrypted_secrets WHERE id = $1",
                    secret_id,
                )
                if val is not None:
                    return str(val)
        except Exception:
            pass
        return await self._read_pgcrypto_fallback(conn, secret_id)

    async def encrypt_bytes(
        self,
        conn: asyncpg.Connection,
        plaintext: str,
    ) -> bytes:
        """Encrypt a single PII span using pgcrypto AES-256 for feedback_pii_redactions."""
        encrypted = await conn.fetchval(
            "SELECT pgp_sym_encrypt($1, $2, 'cipher-algo=aes256')",
            plaintext,
            self._fallback_key,
        )
        return bytes(encrypted)

    async def decrypt_bytes(
        self,
        conn: asyncpg.Connection,
        ciphertext: bytes,
    ) -> str:
        """Decrypt an encrypted PII span from feedback_pii_redactions."""
        decrypted = await conn.fetchval(
            "SELECT pgp_sym_decrypt($1, $2)",
            ciphertext,
            self._fallback_key,
        )
        return str(decrypted)

    async def _store_pgcrypto_fallback(
        self,
        conn: asyncpg.Connection,
        plaintext: str,
        name: str,
        description: str,
    ) -> UUID:
        await conn.execute(
            """
            CREATE TABLE IF NOT EXISTS _internal_pgcrypto_secrets (
                id UUID PRIMARY KEY,
                name TEXT NOT NULL,
                description TEXT NOT NULL DEFAULT '',
                ciphertext BYTEA NOT NULL,
                created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
            )
            """
        )
        secret_id = uuid4()
        await conn.execute(
            """
            INSERT INTO _internal_pgcrypto_secrets (id, name, description, ciphertext)
            VALUES ($1, $2, $3, pgp_sym_encrypt($4, $5, 'cipher-algo=aes256'))
            """,
            secret_id,
            name,
            description,
            plaintext,
            self._fallback_key,
        )
        return secret_id

    async def _read_pgcrypto_fallback(
        self,
        conn: asyncpg.Connection,
        secret_id: UUID,
    ) -> str | None:
        exists = await conn.fetchval(
            "SELECT to_regclass('public._internal_pgcrypto_secrets') IS NOT NULL"
        )
        if not exists:
            return None
        val = await conn.fetchval(
            """
            SELECT pgp_sym_decrypt(ciphertext, $2)
            FROM _internal_pgcrypto_secrets
            WHERE id = $1
            """,
            secret_id,
            self._fallback_key,
        )
        return str(val) if val is not None else None
