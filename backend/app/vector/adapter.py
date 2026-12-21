"""VectorStoreAdapter Python Protocol matching Architecture.md §3."""
from __future__ import annotations

from typing import Any, Literal, Protocol
from uuid import UUID

from pydantic import BaseModel, Field, field_validator

CollectionKind = Literal["snippets", "feedback", "observations"]
ScalarMetadataValue = str | int | float | bool


class VectorRecord(BaseModel):
    id: str = Field(min_length=1)
    embedding: list[float] = Field(min_length=1)
    document: str = ""
    metadata: dict[str, ScalarMetadataValue] = Field(default_factory=dict)

    @field_validator("metadata")
    @classmethod
    def validate_scalar_metadata(
        cls,
        value: dict[str, Any],
    ) -> dict[str, ScalarMetadataValue]:
        for k, v in value.items():
            if not isinstance(v, (str, int, float, bool)):
                raise ValueError(
                    f"Vector metadata key '{k}' must be scalar (str, int, float, bool), got {type(v).__name__}."
                )
        return value


class VectorMatch(BaseModel):
    id: str
    distance: float
    similarity: float
    document: str = ""
    metadata: dict[str, Any] = Field(default_factory=dict)


class VectorStoreAdapter(Protocol):
    async def heartbeat(self) -> bool: ...

    async def ensure_tenant_collections(self, org_id: UUID) -> None: ...

    async def upsert_vectors(
        self,
        org_id: UUID,
        collection_kind: CollectionKind,
        records: list[VectorRecord],
    ) -> int: ...

    async def query_similar(
        self,
        org_id: UUID,
        collection_kind: CollectionKind,
        query_embedding: list[float],
        top_k: int,
        metadata_filter: dict[str, Any] | None = None,
    ) -> list[VectorMatch]: ...

    async def delete_by_ids(
        self,
        org_id: UUID,
        collection_kind: CollectionKind,
        ids: list[str],
    ) -> int: ...

    async def delete_by_filter(
        self,
        org_id: UUID,
        collection_kind: CollectionKind,
        metadata_filter: dict[str, Any],
    ) -> int: ...

    async def count_by_filter(
        self,
        org_id: UUID,
        collection_kind: CollectionKind,
        metadata_filter: dict[str, Any] | None = None,
    ) -> int: ...

    async def drop_tenant(self, org_id: UUID) -> None: ...
