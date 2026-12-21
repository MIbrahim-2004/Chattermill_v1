"""Application configuration loaded via Pydantic v2 BaseSettings from root .env."""
from __future__ import annotations

from functools import lru_cache
from pathlib import Path
from typing import Literal
from urllib.parse import urlparse

from pydantic import Field, SecretStr
from pydantic_settings import BaseSettings, SettingsConfigDict

REPO_ROOT = Path(__file__).resolve().parents[3]
ROOT_ENV_PATH = REPO_ROOT / ".env"


class Settings(BaseSettings):
    """Strongly typed runtime settings matching the root .env contract."""

    model_config = SettingsConfigDict(
        env_file=str(ROOT_ENV_PATH),
        env_file_encoding="utf-8",
        extra="ignore",
        case_sensitive=False,
    )

    # Supabase Cloud credentials (exact variable names from existing .env)
    next_public_supabase_url: str = Field(alias="NEXT_PUBLIC_SUPABASE_URL")
    next_public_supabase_publishable_key: str = Field(alias="NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY")
    database_url: SecretStr = Field(alias="DATABASE_URL")
    supabase_secret_key: SecretStr = Field(alias="SUPABASE_SECRET_KEY")

    # LLM Router & Gemini configuration
    llm_provider: Literal["gemini", "openai", "anthropic", "vllm"] = Field(
        default="gemini",
        alias="LLM_PROVIDER",
    )
    gemini_api_key: SecretStr = Field(alias="GEMINI_API_KEY")
    gemini_model: str = Field(default="gemini-2.5-flash-lite", alias="GEMINI_MODEL")

    # Local ChromaDB HTTP Server (native .venv, zero Docker)
    chroma_host: str = Field(default="127.0.0.1", alias="CHROMA_HOST")
    chroma_port: int = Field(default=8001, alias="CHROMA_PORT")
    chroma_persist_dir: str = Field(
        default=str(REPO_ROOT / "data" / "chroma"),
        alias="CHROMA_PERSIST_DIR",
    )
    chroma_shards: str = Field(default="", alias="CHROMA_SHARDS")

    # Runtime & ML controls
    ml_execution_mode: Literal["dev_light", "full_local"] = Field(
        default="dev_light",
        alias="ML_EXECUTION_MODE",
    )
    app_env: str = Field(default="development", alias="APP_ENV")
    log_level: str = Field(default="INFO", alias="LOG_LEVEL")
    api_host: str = Field(default="127.0.0.1", alias="API_HOST")
    api_port: int = Field(default=8000, alias="API_PORT")
    cors_origins: str = Field(
        default="http://localhost:5173,http://127.0.0.1:5173",
        alias="CORS_ORIGINS",
    )
    db_pool_min_size: int = Field(default=2, alias="DB_POOL_MIN_SIZE")
    db_pool_max_size: int = Field(default=10, alias="DB_POOL_MAX_SIZE")

    @property
    def cors_origin_list(self) -> list[str]:
        return [origin.strip() for origin in self.cors_origins.split(",") if origin.strip()]

    @property
    def is_transaction_pooler(self) -> bool:
        """Detect Supabase PgBouncer transaction-mode pooler (port 6543)."""
        parsed = urlparse(self.database_url.get_secret_value())
        return parsed.port == 6543

    @property
    def chroma_shard_endpoints(self) -> list[tuple[str, int]]:
        """Parse optional comma-separated CHROMA_SHARDS='host:port,...' or single default node."""
        if self.chroma_shards.strip():
            endpoints: list[tuple[str, int]] = []
            for raw in self.chroma_shards.split(","):
                item = raw.strip()
                if not item:
                    continue
                host, port_str = item.rsplit(":", 1)
                endpoints.append((host, int(port_str)))
            if endpoints:
                return endpoints
        return [(self.chroma_host, self.chroma_port)]


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    return Settings()  # type: ignore[call-arg]
