"""Vector store abstraction layer (ChromaDB primary + swappable FAISS stub)."""
from app.vector.adapter import CollectionKind, VectorMatch, VectorRecord, VectorStoreAdapter
from app.vector.chroma_adapter import ChromaVectorStoreAdapter
from app.vector.faiss_stub import FAISSVectorStoreAdapter

__all__ = [
    "CollectionKind",
    "VectorMatch",
    "VectorRecord",
    "VectorStoreAdapter",
    "ChromaVectorStoreAdapter",
    "FAISSVectorStoreAdapter",
]
