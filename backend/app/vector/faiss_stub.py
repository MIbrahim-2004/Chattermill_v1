"""Optional FAISSVectorStoreAdapter interface stub for dedicated single-tenant Enterprise deployments."""
from __future__ import annotations

from typing import Any
from uuid import UUID

from app.vector.adapter import CollectionKind, VectorMatch, VectorRecord

_STUB_MSG = (
    "FAISSVectorStoreAdapter is a swappable interface stub reserved for dedicated single-tenant "
    "Enterprise deployments (50M+ vectors). Use ChromaVectorStoreAdapter for standard multi-tenant SaaS."
)


class FAISSVectorStoreAdapter:
    async def heartbeat(self) -> bool:
        raise NotImplementedError(_STUB_MSG)

    async def ensure_tenant_collections(self, org_id: UUID) -> None:
        raise NotImplementedError(_STUB_MSG)

    async def upsert_vectors(
        self,
        org_id: UUID,
        collection_kind: CollectionKind,
        records: list[VectorRecord],
    ) -> int:
        raise NotImplementedError(_STUB_MSG)

    async def query_similar(
        self,
        org_id: UUID,
        collection_kind: CollectionKind,
        query_embedding: list[float],
        top_k: int,
        metadata_filter: dict[str, Any] | None = None,
    ) -> list[VectorMatch]:
        raise NotImplementedError(_STUB_MSG)

    async def delete_by_ids(
        self,
        org_id: UUID,
        collection_kind: CollectionKind,
        ids: list[str],
    ) -> int:
        raise NotImplementedError(_STUB_MSG)

    async def delete_by_filter(
        self,
        org_id: UUID,
        collection_kind: CollectionKind,
        metadata_filter: dict[str, Any],
    ) -> int:
        raise NotImplementedError(_STUB_MSG)

    async def count_by_filter(
        self,
        org_id: UUID,
        collection_kind: CollectionKind,
        metadata_filter: dict[str, Any] | None = None,
    ) -> int:
        raise NotImplementedError(_STUB_MSG)

    async def drop_tenant(self, org_id: UUID) -> None:
        raise NotImplementedError(_STUB_MSG)
