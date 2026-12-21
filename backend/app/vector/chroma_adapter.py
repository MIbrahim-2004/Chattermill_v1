"""Production ChromaDB AsyncHttpClient implementation of VectorStoreAdapter."""
from __future__ import annotations

import hashlib
from contextlib import suppress
from typing import Any
from uuid import UUID

import chromadb
from chromadb.config import Settings as ChromaClientSettings

from app.core.config import Settings
from app.core.logging import get_logger
from app.vector.adapter import CollectionKind, VectorMatch, VectorRecord

logger = get_logger("app.vector.chroma")

ALL_COLLECTION_KINDS: tuple[CollectionKind, ...] = ("snippets", "feedback", "observations")


def collection_name_for(org_id: UUID, kind: CollectionKind) -> str:
    return f"org_{org_id.hex}_{kind}"


class ChromaVectorStoreAdapter:
    """
    Multi-tenant ChromaDB adapter using physically isolated per-organization collections
    and deterministic SHA-256 tenant shard routing over native Chroma HTTP server(s).
    """

    def __init__(self, settings: Settings) -> None:
        self._endpoints = settings.chroma_shard_endpoints
        self._clients: dict[int, Any] = {}

    def shard_index_for(self, org_id: UUID) -> int:
        digest = hashlib.sha256(str(org_id).encode("utf-8")).hexdigest()
        return int(digest, 16) % len(self._endpoints)

    async def _get_client(self, shard_idx: int = 0) -> Any:
        if shard_idx not in self._clients:
            host, port = self._endpoints[shard_idx]
            self._clients[shard_idx] = await chromadb.AsyncHttpClient(
                host=host,
                port=port,
                settings=ChromaClientSettings(anonymized_telemetry=False),
            )
        return self._clients[shard_idx]

    async def _get_collection(self, org_id: UUID, kind: CollectionKind) -> Any:
        client = await self._get_client(self.shard_index_for(org_id))
        return await client.get_or_create_collection(
            name=collection_name_for(org_id, kind),
            metadata={"hnsw:space": "cosine"},
            embedding_function=None,
        )

    async def heartbeat(self) -> bool:
        for shard_idx in range(len(self._endpoints)):
            client = await self._get_client(shard_idx)
            hb = await client.heartbeat()
            if not hb:
                return False
        return True

    async def ensure_tenant_collections(self, org_id: UUID) -> None:
        for kind in ALL_COLLECTION_KINDS:
            await self._get_collection(org_id, kind)

    async def upsert_vectors(
        self,
        org_id: UUID,
        collection_kind: CollectionKind,
        records: list[VectorRecord],
    ) -> int:
        if not records:
            return 0
        collection = await self._get_collection(org_id, collection_kind)
        org_str = str(org_id)
        ids: list[str] = []
        embeddings: list[list[float]] = []
        documents: list[str] = []
        metadatas: list[dict[str, str | int | float | bool]] = []

        for rec in records:
            meta = dict(rec.metadata)
            if "org_id" in meta and str(meta["org_id"]) != org_str:
                raise PermissionError(
                    f"Cross-tenant vector upsert rejected: metadata org_id={meta['org_id']} != {org_str}"
                )
            meta["org_id"] = org_str
            ids.append(rec.id)
            embeddings.append(rec.embedding)
            documents.append(rec.document)
            metadatas.append(meta)

        await collection.upsert(
            ids=ids,
            embeddings=embeddings,
            documents=documents,
            metadatas=metadatas,
        )
        return len(records)

    @staticmethod
    def _compose_tenant_where(
        org_id: UUID,
        metadata_filter: dict[str, Any] | None,
    ) -> dict[str, Any]:
        org_clause = {"org_id": {"$eq": str(org_id)}}
        if not metadata_filter:
            return org_clause
        # Block any caller-supplied org_id tampering
        if "org_id" in metadata_filter:
            val = metadata_filter["org_id"]
            if val != str(org_id) and val != {"$eq": str(org_id)}:
                raise PermissionError("Cross-tenant org_id filter injection rejected.")
        return {"$and": [org_clause, metadata_filter]}

    async def query_similar(
        self,
        org_id: UUID,
        collection_kind: CollectionKind,
        query_embedding: list[float],
        top_k: int,
        metadata_filter: dict[str, Any] | None = None,
    ) -> list[VectorMatch]:
        if top_k <= 0:
            return []
        collection = await self._get_collection(org_id, collection_kind)
        total = await collection.count()
        if total == 0:
            return []

        where = self._compose_tenant_where(org_id, metadata_filter)
        n_results = min(top_k, total)
        raw = await collection.query(
            query_embeddings=[query_embedding],
            n_results=n_results,
            where=where,
            include=["documents", "metadatas", "distances"],
        )

        ids_list = (raw.get("ids") or [[]])[0]
        docs_list = (raw.get("documents") or [[]])[0]
        metas_list = (raw.get("metadatas") or [[]])[0]
        dists_list = (raw.get("distances") or [[]])[0]

        org_str = str(org_id)
        matches: list[VectorMatch] = []
        for idx, vec_id in enumerate(ids_list):
            meta = metas_list[idx] if idx < len(metas_list) and metas_list[idx] else {}
            if meta.get("org_id") != org_str:
                raise RuntimeError(
                    f"CRITICAL TENANT ISOLATION VIOLATION: vector {vec_id} org_id={meta.get('org_id')} != {org_str}"
                )
            dist = float(dists_list[idx]) if idx < len(dists_list) else 1.0
            sim = max(-1.0, min(1.0, 1.0 - dist))
            doc = docs_list[idx] if idx < len(docs_list) and docs_list[idx] else ""
            matches.append(
                VectorMatch(
                    id=str(vec_id),
                    distance=dist,
                    similarity=sim,
                    document=str(doc),
                    metadata=dict(meta),
                )
            )
        return matches

    async def delete_by_ids(
        self,
        org_id: UUID,
        collection_kind: CollectionKind,
        ids: list[str],
    ) -> int:
        if not ids:
            return 0
        collection = await self._get_collection(org_id, collection_kind)
        existing = await collection.get(ids=ids, include=[])
        found_ids = existing.get("ids") or []
        if not found_ids:
            return 0
        await collection.delete(ids=found_ids)
        return len(found_ids)

    async def delete_by_filter(
        self,
        org_id: UUID,
        collection_kind: CollectionKind,
        metadata_filter: dict[str, Any],
    ) -> int:
        collection = await self._get_collection(org_id, collection_kind)
        where = self._compose_tenant_where(org_id, metadata_filter)
        existing = await collection.get(where=where, include=[])
        found_ids = existing.get("ids") or []
        if not found_ids:
            return 0
        await collection.delete(ids=found_ids)
        return len(found_ids)

    async def count_by_filter(
        self,
        org_id: UUID,
        collection_kind: CollectionKind,
        metadata_filter: dict[str, Any] | None = None,
    ) -> int:
        collection = await self._get_collection(org_id, collection_kind)
        if not metadata_filter:
            return int(await collection.count())
        where = self._compose_tenant_where(org_id, metadata_filter)
        existing = await collection.get(where=where, include=[])
        return len(existing.get("ids") or [])

    async def drop_tenant(self, org_id: UUID) -> None:
        client = await self._get_client(self.shard_index_for(org_id))
        for kind in ALL_COLLECTION_KINDS:
            cname = collection_name_for(org_id, kind)
            with suppress(Exception):
                await client.delete_collection(name=cname)
        logger.info("chroma_tenant_dropped", organization_id=str(org_id))

    async def aclose(self) -> None:
        for client in self._clients.values():
            server = getattr(client, "_server", None)
            if server is not None and hasattr(server, "_cleanup"):
                with suppress(Exception):
                    await server._cleanup()
            else:
                for attr in ("_async_client", "_session", "_client"):
                    http_client = getattr(server, attr, None)
                    if http_client is not None and hasattr(http_client, "aclose"):
                        with suppress(Exception):
                            await http_client.aclose()
        self._clients.clear()
