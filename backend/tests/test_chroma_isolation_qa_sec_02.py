"""QA-SEC-02: Live ChromaDB Cross-Tenant Isolation & GDPR Hard-Delete Verification."""
from __future__ import annotations

import math
from uuid import uuid4

import pytest
from app.vector.adapter import VectorRecord
from app.vector.chroma_adapter import ChromaVectorStoreAdapter


def _unit_vec(dim: int, hot_index: int) -> list[float]:
    vec = [0.001] * dim
    vec[hot_index] = 1.0
    norm = math.sqrt(sum(v * v for v in vec))
    return [v / norm for v in vec]


@pytest.mark.asyncio
async def test_chroma_cross_tenant_isolation_and_gdpr_delete_qa_sec_02(
    vector_store: ChromaVectorStoreAdapter,
) -> None:
    assert await vector_store.heartbeat() is True

    org_a = uuid4()
    org_b = uuid4()
    fb_a = str(uuid4())
    fb_b_gdpr = str(uuid4())
    fb_b_keep = str(uuid4())
    canary_vec = _unit_vec(1024, 42)
    other_vec = _unit_vec(1024, 7)

    try:
        await vector_store.ensure_tenant_collections(org_a)
        await vector_store.ensure_tenant_collections(org_b)

        # Upsert Tenant A snippet (different vector) and Tenant B canary snippet
        await vector_store.upsert_vectors(
            org_a,
            "snippets",
            [
                VectorRecord(
                    id=str(uuid4()),
                    embedding=other_vec,
                    document="Tenant A normal shipping praise",
                    metadata={
                        "org_id": str(org_a),
                        "feedback_id": fb_a,
                        "sentiment": "positive",
                        "created_at_ts": 1767225600,
                    },
                )
            ],
        )
        await vector_store.upsert_vectors(
            org_b,
            "snippets",
            [
                VectorRecord(
                    id=str(uuid4()),
                    embedding=canary_vec,
                    document="CANARY_SECRET_ALPHA_9912 confidential Tenant B issue",
                    metadata={
                        "org_id": str(org_b),
                        "feedback_id": fb_b_gdpr,
                        "sentiment": "negative",
                        "created_at_ts": 1767225600,
                    },
                ),
                VectorRecord(
                    id=str(uuid4()),
                    embedding=canary_vec,
                    document="Tenant B other retained snippet",
                    metadata={
                        "org_id": str(org_b),
                        "feedback_id": fb_b_keep,
                        "sentiment": "negative",
                        "created_at_ts": 1767225600,
                    },
                ),
            ],
        )

        # 1. Cross-tenant query: Org A querying with exact Org B canary vector MUST NOT return Org B data
        matches_a = await vector_store.query_similar(
            org_id=org_a,
            collection_kind="snippets",
            query_embedding=canary_vec,
            top_k=10,
        )
        assert all(m.metadata["org_id"] == str(org_a) for m in matches_a)
        assert all("CANARY_SECRET_ALPHA_9912" not in m.document for m in matches_a)

        # 2. Metadata injection attack MUST be rejected with PermissionError
        with pytest.raises(PermissionError):
            await vector_store.query_similar(
                org_id=org_a,
                collection_kind="snippets",
                query_embedding=canary_vec,
                top_k=5,
                metadata_filter={"org_id": {"$ne": str(org_a)}},
            )

        # 3. Cross-tenant upsert tampering MUST be rejected with PermissionError
        with pytest.raises(PermissionError):
            await vector_store.upsert_vectors(
                org_a,
                "snippets",
                [
                    VectorRecord(
                        id=str(uuid4()),
                        embedding=canary_vec,
                        document="Tampered org_id",
                        metadata={"org_id": str(org_b)},
                    )
                ],
            )

        # 4. GDPR hard-delete by feedback_id immediately purges target vectors while preserving siblings
        assert await vector_store.count_by_filter(org_b, "snippets", {"feedback_id": {"$eq": fb_b_gdpr}}) == 1
        deleted_count = await vector_store.delete_by_filter(
            org_b,
            "snippets",
            {"feedback_id": {"$eq": fb_b_gdpr}},
        )
        assert deleted_count == 1
        assert await vector_store.count_by_filter(org_b, "snippets", {"feedback_id": {"$eq": fb_b_gdpr}}) == 0
        assert await vector_store.count_by_filter(org_b, "snippets", {"feedback_id": {"$eq": fb_b_keep}}) == 1
    finally:
        await vector_store.drop_tenant(org_a)
        await vector_store.drop_tenant(org_b)
