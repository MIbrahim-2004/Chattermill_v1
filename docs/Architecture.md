# System Architecture Specification (`Architecture.md`)

> **Document Scope:** Complete end-to-end production architecture for the Unified Customer Intelligence & Voice of the Customer (VoC) platform, built strictly on the locked technology stack: **Python 3.11+ & FastAPI**, **React (TypeScript, Vite, TailwindCSS, TanStack Query, Zustand, ECharts)**, **ChromaDB (via swappable `VectorStoreAdapter`)**, and **Supabase (PostgreSQL, Auth, RLS, Storage, Realtime, Vault, `pg_cron`)**.
>
> **Cross-References:** [features.md](./features.md) | [Database_Schema.md](./Database_Schema.md) | [API_Contract.md](./API_Contract.md) | [AI_ML_Pipeline.md](./AI_ML_Pipeline.md) | [UI_UX_Specs.md](./UI_UX_Specs.md) | [Verification_Audit_QA.md](./Verification_Audit_QA.md) | [plan.md](./plan.md) | [progress.md](./progress.md)

---

## 1. Locked Technology Stack & Architectural Principles

| Layer | Mandated Technology | Specific Responsibility |
| :--- | :--- | :--- |
| **Frontend SPA** | React 18+, TypeScript 5+, Vite, TailwindCSS, TanStack Query v5, Zustand, Apache ECharts, TanStack Table, `react-grid-layout`, `@supabase/supabase-js` | Multi-screen CX workbench, filter DSL builder, interactive diverging Impact charts, streaming Lyra Agent UI, Supabase Auth/Realtime client |
| **Backend API & BFF** | Python 3.11+, FastAPI (async), Pydantic v2, Uvicorn/Gunicorn, `asyncpg` / SQLAlchemy 2.0 async, `httpx`, `WeasyPrint` | REST `/api/v1` API, SSE streaming (Lyra Agent & Summaries), RBAC/Quota middleware, MCP Server mount (`/mcp/v1`), inbound webhooks |
| **Async Workers & AI Engine** | Pure Python 3.11+ `asyncio` worker daemons, `presidio-analyzer`/`spacy`, `faster-whisper`, `sentence-transformers` (`BAAI/bge-m3`), `scikit-learn`/`scipy`/`hdbscan`, Provider-agnostic LLM HTTP router | Native PostgreSQL `SKIP LOCKED` job execution: ingestion, transcription, translation, PII redaction, hybrid ABSA, Observation clustering, rollups, anomaly detection, Proactive Insights, workflows, GDPR cascade, exports |
| **Vector Store** | **ChromaDB** (Client-Server HTTP mode via `chromadb.AsyncHttpClient`) behind `VectorStoreAdapter` Python Protocol | Tenant-isolated dense vector collections (`snippets`, `feedback`, `observations`), metadata pre-filtering, atomic upsert & GDPR hard-delete |
| **Primary Data, Auth, Storage, Realtime & Scheduling** | **Supabase** (PostgreSQL 15+, Row-Level Security [RLS], Supabase Auth SAML/OIDC/MFA, Supabase Storage, Supabase Realtime, Supabase Vault/`pgsodium`, `pg_cron`, `pg_trgm`, `tsvector`) | System of record, full-text/fuzzy search, transactional job queue, pre-aggregated analytical rollups, encrypted connector secrets, scheduled triggers, live UI events, raw file/PDF/CSV/snapshot storage |

### Strict Stack-Lock Compliance Guarantee
Every distributed system capability is implemented natively inside the locked stack with **zero external message brokers, external search clusters, external cache daemons, external workflow orchestrators, or secondary backend runtimes**:
- **Async Job Queueing & Retries** -> PostgreSQL `job_queue` + `job_dead_letters` using `SELECT ... FOR UPDATE SKIP LOCKED` + worker heartbeat leases.
- **Scheduled Cron & Recurring Pipelines** -> Supabase `pg_cron` inserting idempotent jobs into `job_queue`.
- **Full-Text & Fuzzy Search** -> PostgreSQL `tsvector` GIN indexes + `pg_trgm` trigram indexes fused with ChromaDB dense search via Reciprocal Rank Fusion (RRF).
- **Dashboard & Query Caching** -> PostgreSQL pre-aggregated rollup tables (`daily_metric_rollups`, `daily_theme_rollups`, `impact_analysis_cache`) + FastAPI in-process bounded TTL/LRU cache invalidated via PostgreSQL `LISTEN/NOTIFY`.
- **Real-Time UI Notifications** -> Supabase Realtime (`postgres_changes` & broadcast channels).
- **Secrets & PII Encryption** -> Supabase Vault (`pgsodium` AEAD encryption).

---

## 2. High-Level System Architecture Diagram

```mermaid
flowchart TB
    subgraph Clients["Client Surfaces"]
        SPA["React SPA (Vite + TS + Tailwind + ECharts)"]
        ExtAI["External AI Agents (Claude / ChatGPT via MCP)"]
        ChatOps["Slack / Microsoft Teams Bots"]
        APIClient["Customer Ingestion API & Webhooks"]
    end

    subgraph Edge["FastAPI API Gateway & BFF (Python 3.11+ Async)"]
        AuthMW["Auth, SSO/MFA, RBAC & Space Guard"]
        QuotaMW["Plan Entitlement, Rate-Limit & Quota Guard"]
        REST["REST API (/api/v1/*) + SSE Streaming"]
        MCP["Mounted MCP Server (/mcp/v1 Streamable HTTP/SSE)"]
        WH["Inbound Webhooks (/api/v1/webhooks/inbound/*)"]
        MemCache["In-Process TTL/LRU Cache + PG LISTEN/NOTIFY"]
    end

    subgraph Workers["Python Async Worker Pools (Native asyncio)"]
        WIngest["Ingestion & Connector Poller Pool"]
        WNLP["Lyra NLP/ABSA/Clustering Pool"]
        WAgent["Analytics, Anomaly, Stories & Export Pool"]
        WWorkflow["Workflow, Alert & GDPR Cascade Pool"]
    end

    subgraph AIEngine["Lyra AI / ML Engine (Python)"]
        PII["Presidio NER + Regex PII Engine"]
        STT["Whisper Audio Transcription"]
        Embed["BAAI/bge-m3 Embedding Service"]
        ABSA["Hybrid Taxonomy + ABSA Classifier"]
        Cluster["Observation Clustering & Span Extractor"]
        LLMRouter["Provider-Agnostic ZDR LLM Router"]
    end

    subgraph VectorLayer["Vector Store Layer"]
        VAdapter["VectorStoreAdapter (Python Protocol)"]
        Chroma["ChromaDB HTTP Server (Per-Org Isolated Collections)"]
    end

    subgraph Supabase["Supabase Platform"]
        PG[("PostgreSQL 15+ (RLS, Partitioned Feedback, Rollups, tsvector, job_queue)")]
        SBAuth["Supabase Auth (JWT, SAML 2.0/OIDC, TOTP MFA)"]
        SBStorage["Supabase Storage (CSV, Audio, PDF/CSV Exports, Chroma Snapshots)"]
        SBRealtime["Supabase Realtime (Sync Progress, Alerts, Live Feed)"]
        SBVault["Supabase Vault (OAuth Tokens, Webhook Secrets, PII Keys)"]
        PGCron["pg_cron Scheduler (Syncs, Rollups, Anomalies, Stories, Quota Reset)"]
    end

    subgraph External["External Ecosystem"]
        Connectors["70 Native Channels (Zendesk, Qualtrics, Trustpilot, Gong, Salesforce...)"]
        Targets["Outbound Targets (Slack, Teams, Email, Jira, Linear, Webhooks)"]
    end

    SPA -->|HTTPS + JWT| AuthMW
    SPA <-->|WebSocket| SBRealtime
    SPA -->|Direct Signed Upload| SBStorage
    ExtAI -->|MCP HTTP/SSE + OAuth/API Key| MCP
    ChatOps -->|Signed Webhook| REST
    APIClient -->|Bearer API Key / HMAC| REST
    APIClient -->|HMAC-SHA256| WH

    AuthMW --> QuotaMW --> REST
    AuthMW --> QuotaMW --> MCP
    REST <--> MemCache
    REST <--> PG
    REST <--> VAdapter
    REST --> SBStorage
    WH --> PG
    AuthMW <--> SBAuth

    PGCron -->|Enqueue Jobs| PG
    PG <-->|SKIP LOCKED Poll| WIngest
    PG <-->|SKIP LOCKED Poll| WNLP
    PG <-->|SKIP LOCKED Poll| WAgent
    PG <-->|SKIP LOCKED Poll| WWorkflow

    WIngest <-->|OAuth via Vault| Connectors
    WIngest --> SBVault
    WIngest --> SBStorage
    WNLP --> PII & STT & Embed & ABSA & Cluster
    ABSA & Cluster & WAgent --> LLMRouter
    WNLP & WAgent & WWorkflow <--> VAdapter
    VAdapter <--> Chroma
    Chroma -.->|Scheduled Snapshots| SBStorage
    WWorkflow --> Targets
    WAgent --> SBStorage
```

### Runtime Component Topology (ASCII Deployment View)

```text
+------------------------------------------------------------------------------+
|                         HTTPS Load Balancer / TLS                            |
+----------------------+---------------------------------+---------------------+
                       |                                 |
         Static SPA Assets                        API / SSE / MCP Traffic
                       v                                 v
        +-----------------------------+   +------------------------------------+
        | React SPA Static Bundle     |   | FastAPI API Pods (N x Uvicorn)     |
        | (Vite Build on CDN/Static)  |   | - /api/v1/*  - /mcp/v1  - /health  |
        +-----------------------------+   +----+------------------+------------+
                                               |                  |
                          +--------------------+                  +------------------+
                          v                                                          v
        +-----------------------------------------+     +--------------------------------------+
        | Supabase Managed Platform               |     | ChromaDB HTTP Service (Stateful)     |
        | - PostgreSQL 15+ (Primary + Read Pool)  |     | - Per-org collections (HNSW + SQLite)|
        | - PgBouncer Transaction/Session Pool    |     | - Persistent NVMe Volume             |
        | - Auth (SSO SAML/OIDC + MFA)            |     | - Nightly Snapshots -> SB Storage    |
        | - Storage + Realtime + Vault + pg_cron  |     +------------------+-------------------+
        +-----------------+-----------------------+                        ^
                          ^                                                |
                          | SKIP LOCKED Queue + Rollups + Vault            | AsyncHttpClient
        +-----------------+------------------------------------------------+-------------------+
        | Python 3.11+ Async Worker Containers (Independently Horizontally Scalable Pools)     |
        | [Pool 1: ingestion-workers] [Pool 2: nlp-ml-workers] [Pool 3: analytics-agent-workers]|
        +--------------------------------------------------------------------------------------+
```

---

## 3. Architectural Decision Record (ADR-001): ChromaDB vs. FAISS

### Context
The platform requires high-throughput vector storage for 3 distinct embedding workloads across multi-tenant organizations:
1. **Observation Clustering & Assignment** (nearest-neighbor search against active Observation centroids and sibling snippets during continuous ingestion).
2. **Hybrid Semantic Search** in Feedback Explorer (dense similarity fused with PostgreSQL full-text search under strict Space, date range, channel, and sentiment filters).
3. **Lyra Agent Grounded Quote Retrieval** (retrieving verified snippets restricted to a tenant's Space and RBAC visibility).

Hard architectural constraints include strict multi-tenant isolation, exact metadata pre-filtering, atomic GDPR right-to-erasure hard deletes, and safe concurrent reads/writes across multiple FastAPI Uvicorn workers and Python async worker pools.

### Rigorous 8-Criteria Decision Matrix (Weighted 1–5 Scale)

| Evaluation Criterion | Weight | **ChromaDB (Client-Server HTTP Mode)** | Score | **FAISS (In-Process C++ Index Library)** | Score |
| :--- | :---: | :--- | :---: | :--- | :---: |
| **1. Multi-Tenant Isolation** | 15% | Native tenant/database namespaces and isolated per-organization collections (`org_{hex}_snippets`). Zero cross-tenant index sharing; trivial tenant drop (`delete_collection`). | **5/5** | Raw vector index files only. Requires building custom tenant registry, per-tenant file-path routing, manual LRU index loading/eviction in RAM, and custom cross-tenant guardrails. | **2/5** |
| **2. Metadata Pre-Filtering** | 15% | First-class SQLite/metadata `where` pre-filtering (`org_id`, `source_id`, `sentiment`, `created_at_ts`, `observation_id`, `space_*`) applied inside query execution, preserving accurate Top-K recall on narrow slices. | **5/5** | Zero native metadata storage or filtering. Requires either external bitmap ID mapping (`IDSelectorBatch`) or error-prone post-filtering that collapses Top-K recall on selective Space/date filters. | **1/5** |
| **3. Incremental Upsert & GDPR Hard-Delete** | 15% | Atomic `upsert(ids, embeddings, metadatas)` and hard `delete(ids=...)` / `delete(where={"feedback_id": ...})` that immediately removes vectors from query results and purges metadata without full index rebuild. | **5/5** | `IndexHNSW` does not support true deletion; `IndexIDMap2` with `IndexFlat`/`IndexIVF` requires periodic full-index compaction rebuilds to physically erase GDPR-deleted embeddings from disk/memory. | **2/5** |
| **4. Persistence & Backup/Recovery** | 10% | Built-in durable storage (SQLite WAL + HNSW binary segments) on persistent volume; cleanly snapshotted via checkpoint tarball to Supabase Storage with deterministic point-in-time recovery. | **4/5** | Manual `faiss.write_index()` serialization plus separate companion ID-to-UUID mapping files; vulnerable to split-brain corruption on crash between index write and ID-map write. | **2/5** |
| **5. Memory Footprint** | 10% | Loads HNSW segments per active collection into memory with server-side LRU unloading for inactive tenants; moderate RAM footprint (~4–6 KB per 1024-d float32 vector + metadata). | **3/5** | Industry-leading compression via `IndexIVFPQ` / scalar quantization (4x–16x smaller RAM footprint at 100M+ vectors in a single monolithic index). | **5/5** |
| **6. Hybrid Search Support** | 10% | Native dense cosine similarity + `where_document` lexical filtering, seamlessly combined with PostgreSQL `tsvector`/`pg_trgm` via FastAPI Reciprocal Rank Fusion (RRF). | **4/5** | Pure dense vector distance search only; lexical/metadata intersection must be entirely orchestrated externally. | **2/5** |
| **7. Python / FastAPI Multi-Worker Integration** | 15% | Official `chromadb.AsyncHttpClient` communicates over HTTP from any number of Uvicorn API workers and async ingestion workers concurrently with zero local file-lock contention. | **5/5** | In-process library bound to a single OS process; concurrent writes from multiple FastAPI/worker processes corrupt local index files unless wrapped in a bespoke custom RPC microservice. | **2/5** |
| **8. Horizontal Scaling** | 10% | Shards cleanly by deterministic `hash(organization_id) % N` across independent ChromaDB HTTP nodes behind `VectorStoreAdapter` (since every query is strictly single-tenant). | **4/5** | Requires building a custom sharded Python/FAISS daemon fleet, replication protocol, and lock manager from scratch. | **2/5** |
| **Weighted Total Score** | **100%** | **Selected Primary Engine** | **4.50 / 5.00** | **Retained as Optional Adapter for Dedicated Single-Tenant Enterprise** | **2.15 / 5.00** |

### Final Architectural Verdict
- **Primary Engine:** **ChromaDB (Client-Server HTTP Mode)** accessed via `chromadb.AsyncHttpClient`, partitioned strictly into per-organization collections (`org_{org_id_hex}_snippets`, `org_{org_id_hex}_feedback`, `org_{org_id_hex}_observations`), with horizontal tenant sharding (`shard = sha256(org_id) % len(CHROMA_SHARDS)`).
- **Clean Swappable Abstraction (`VectorStoreAdapter`):** All FastAPI services and Python workers interact exclusively with a typed Python `Protocol` so a dedicated single-tenant Enterprise deployment exceeding 50M+ vectors in one org can swap in a `FAISSVectorStoreAdapter` (wrapping a dedicated single-writer FAISS service with PQ compression) without changing a single line of NLP, Search, or Lyra Agent logic:

```python
# Architectural Contract (Specification Only — Implemented in Phase 3)
class VectorStoreAdapter(Protocol):
    async def ensure_tenant_collections(self, org_id: UUID) -> None: ...
    async def upsert_vectors(
        self,
        org_id: UUID,
        collection_kind: Literal["snippets", "feedback", "observations"],
        records: list[VectorRecord],  # id, embedding (1024-d float32), document, metadata
    ) -> int: ...
    async def query_similar(
        self,
        org_id: UUID,
        collection_kind: Literal["snippets", "feedback", "observations"],
        query_embedding: list[float],
        top_k: int,
        metadata_filter: dict[str, Any],
    ) -> list[VectorMatch]: ...
    async def delete_by_ids(
        self,
        org_id: UUID,
        collection_kind: Literal["snippets", "feedback", "observations"],
        ids: list[str],
    ) -> int: ...
    async def delete_by_filter(
        self,
        org_id: UUID,
        collection_kind: Literal["snippets", "feedback", "observations"],
        metadata_filter: dict[str, Any],
    ) -> int: ...
    async def drop_tenant(self, org_id: UUID) -> None: ...
```

---

## 4. Native PostgreSQL Job Queue, Background Workers & Scheduling

To operate reliably at high ingestion and analytics volume without any external message broker or task orchestrator, all asynchronous work executes through a hardened PostgreSQL transactional queue paired with Supabase `pg_cron`.

### 4.1 Transactional Queue Mechanics (`job_queue` + `job_dead_letters`)
- **Atomic Enqueue:** Jobs are inserted inside the same PostgreSQL transaction as domain state changes (Transactional Outbox guarantee: e.g., inserting a batch of `feedback_items` and enqueuing `nlp_process_feedback` commit atomically — zero orphaned or lost work).
- **Idempotency Keys:** Every job carries an optional unique partial index on `(organization_id, idempotency_key) WHERE status IN ('pending', 'running')`, preventing duplicate syncs, duplicate Story runs, or double-processed webhooks.
- **Zero-Contention Worker Claim (`SKIP LOCKED`):**
  ```sql
  WITH next_jobs AS (
      SELECT id
      FROM job_queue
      WHERE queue_name = $1
        AND status = 'pending'
        AND run_after <= NOW()
      ORDER BY priority DESC, run_after ASC, created_at ASC
      LIMIT $2
      FOR UPDATE SKIP LOCKED
  )
  UPDATE job_queue jq
  SET status = 'running',
      locked_by = $3,
      locked_at = NOW(),
      lease_expires_at = NOW() + ($4 || ' seconds')::INTERVAL,
      attempts = attempts + 1,
      updated_at = NOW()
  FROM next_jobs
  WHERE jq.id = next_jobs.id
  RETURNING jq.*;
  ```
- **Worker Heartbeat Leases & Zombie Recovery:**
  - Long-running jobs (e.g., audio transcription, historical theme backfill, PDF generation) extend `lease_expires_at = NOW() + INTERVAL '120 seconds'` every 30 seconds via a background `asyncio` heartbeat coroutine.
  - A `pg_cron` reaper runs every 60 seconds: any job with `status = 'running' AND lease_expires_at < NOW()` is atomically reset to `status = 'pending'` with exponential backoff if `attempts < max_attempts`, or moved to `job_dead_letters` if `attempts >= max_attempts`.
- **Exponential Backoff with Full Jitter:**
  $$\text{delay\_seconds} = \min\left(3600,\; \text{random}\left(0,\; 15 \cdot 2^{\text{attempts}}\right)\right)$$
- **Low-Latency Wakeup:** On job insert, an `AFTER INSERT` PostgreSQL trigger executes `PERFORM pg_notify('job_queue_' || NEW.queue_name, NEW.id::text)`. Python workers keep a lightweight `LISTEN` connection open for near-instant (< 50ms) dispatch, falling back to a 1-second poll timer as a safety net.

### 4.2 Dedicated Queue Lanes & Worker Pools

| Queue Name (`queue_name`) | Worker Pool | Job Types (`job_type`) | Default Lease | Max Attempts | Concurrency Strategy |
| :--- | :--- | :--- | :---: | :---: | :--- |
| `ingestion` | `ingestion-workers` | `connector_poll_sync`, `parse_csv_import`, `process_inbound_webhook`, `transcribe_audio` | 300s | 5 | I/O-bound `asyncio` semaphore (20 concurrent/worker) |
| `nlp_pipeline` | `nlp-ml-workers` | `nlp_enrich_batch`, `backfill_theme`, `cluster_observations`, `reconcile_vector_store` | 180s | 4 | Micro-batched (32–64 items/batch) for GPU/ONNX embedding throughput |
| `analytics` | `analytics-agent-workers` | `refresh_daily_rollups`, `detect_anomalies`, `generate_proactive_story`, `generate_export_csv`, `generate_export_pdf` | 300s | 3 | DB-bound + CPU-bound ProcessPool for WeasyPrint |
| `workflows` | `workflow-gdpr-workers` | `send_digest`, `dispatch_alert`, `create_external_ticket`, `dispatch_outbound_webhook`, `execute_gdpr_erasure`, `snapshot_chromadb` | 120s | 5 | Strict rate-limited outbound HTTP + atomic GDPR lock |

### 4.3 Supabase `pg_cron` Master Schedule

| Schedule Name | Cron Expression (UTC) | Action |
| :--- | :--- | :--- |
| `reap_stale_job_leases` | `* * * * *` (every minute) | Reclaim expired `job_queue` leases or move exhausted jobs to `job_dead_letters` |
| `schedule_connector_polls` | `*/5 * * * *` (every 5 min) | Enqueue `connector_poll_sync` for active `integrations` whose `next_sync_at <= NOW()` |
| `incremental_rollup_refresh` | `*/10 * * * *` (every 10 min) | Enqueue `refresh_daily_rollups` for orgs with newly enriched feedback since last rollup watermark |
| `hourly_anomaly_scan` | `15 * * * *` (hourly :15) | Enqueue `detect_anomalies` across Enterprise orgs & active Spaces |
| `dispatch_scheduled_workflows` | `*/5 * * * *` (every 5 min) | Enqueue `send_digest` for enabled `workflows` whose `next_run_at <= NOW()` |
| `weekly_proactive_stories` | `0 4 * * 1` (Monday 04:00) | Enqueue `generate_proactive_story` (`top_issues`, `top_praises`, `growing_issues`) for prior Mon–Sun window across all Enterprise Spaces |
| `quarterly_feature_stories` | `0 5 1 1,4,7,10 *` (Quarter day 1) | Enqueue `generate_proactive_story` (`feature_requests`) for prior completed quarter |
| `monthly_quota_rollover` | `0 0 1 * *` (Month day 1) | Provision next month's `usage_quotas` rows and reset Free-tier monthly counters |
| `nightly_vector_reconcile` | `0 2 * * *` (Daily 02:00) | Verify PostgreSQL vs ChromaDB row counts & orphan cleanup + trigger ChromaDB snapshot to Supabase Storage |
| `monthly_partition_provision` | `0 3 25 * *` (25th of month) | Auto-create next 2 months' partitions on `feedback_items` and `audit_logs` |

---

## 5. Multi-Tenancy, Security & Isolation Architecture

### 5.1 Defense-in-Depth 4-Layer Tenant Isolation
1. **Layer 1 — JWT & Auth Context (`FastAPI Auth Dependency`):**
   - Verifies Supabase Auth JWT signature (RS256/ES256 JWKS cached in memory) or hashed `api_keys` bearer token.
   - Enforces MFA check (`aal2`) if `organizations.require_mfa = true`.
   - Resolves `(user_id, organization_id, role_id, permissions_set, allowed_space_ids, allowed_source_ids, plan_tier, entitlements)` into an immutable `RequestContext`.
2. **Layer 2 — PostgreSQL Row-Level Security (RLS):**
   - Every tenant-scoped API query opens a transaction setting session-local variables via `SET LOCAL`:
     - `app.current_org_id = '<org_uuid>'`
     - `app.current_user_id = '<user_uuid>'`
     - `app.allowed_space_ids = '<comma_separated_uuids_or_ALL>'`
     - `app.allowed_source_ids = '<comma_separated_uuids_or_ALL>'`
   - All 54 tables have `ENABLE ROW LEVEL SECURITY` and `FORCE ROW LEVEL SECURITY` (exact policies in [Database_Schema.md](./Database_Schema.md)). Even a bug in application SQL cannot leak another tenant's rows.
   - Background worker processes connect using a dedicated `worker_role` with explicit `SET LOCAL app.current_org_id = $job_org_id` per job execution (never issuing unscoped cross-tenant queries).
3. **Layer 3 — Physical ChromaDB Collection Isolation:**
   - Every organization owns isolated collections prefixed with `org_{org_id.hex}_*`.
   - `VectorStoreAdapter` strictly requires `org_id: UUID` on every method signature and validates returned document metadata `meta["org_id"] == str(org_id)` before returning matches.
   - Any vector search result IDs are ALWAYS re-intersected against PostgreSQL under active RLS (`WHERE id = ANY($vector_ids)`) before leaving the API layer—guaranteeing 100% Space & Data Source ACL consistency.
4. **Layer 4 — Supabase Storage & AI Governance Isolation:**
   - Every Supabase Storage object key is prefixed `{bucket}/{organization_id}/...` with Storage RLS policies matching `auth.jwt()` org membership.
   - Outbound LLM calls pass zero cross-tenant examples, enforce Zero-Data-Retention (ZDR) API headers/contracts, and strip PII prior to leaving the VPC boundary.

### 5.2 Rate Limiting & Quota Enforcement Middleware
- **API Rate Limiting (Native FastAPI + PostgreSQL):**
  - Per-process token bucket (`asyncio` sliding window in FastAPI worker memory for burst protection: Free 60 req/min, Enterprise 600 req/min per org; Ingestion API 1,200 req/min per key) backed by an unlogged PostgreSQL `rate_limit_counters` table for strict distributed enforcement on sensitive endpoints (auth, exports, Lyra Agent, MCP).
  - Standard headers returned on every response: `X-RateLimit-Limit`, `X-RateLimit-Remaining`, `X-RateLimit-Reset`.
- **Monthly Quota Middleware:**
  - Enforced atomically at ingestion commit (`usage_quotas`) AND checked upfront on CSV upload pre-flight and connector sync start so Free-tier organizations halt cleanly at `1,000` items/month without wasting compute.

---

## 6. Caching & Sub-500ms Analytical Performance Strategy

To guarantee `< 500ms` P95 latency for Dashboards, Trend Charts, and Impact Analysis over 10M+ feedback rows strictly inside PostgreSQL + FastAPI:

1. **Pre-Aggregated Rollup Tables (Primary Accelerator):**
   - `daily_metric_rollups`: Granularity `(organization_id, bucket_date, data_source_id, data_type)` storing additive sufficient statistics: `response_count`, `with_text_count`, `promoter_count`, `passive_count`, `detractor_count`, `csat_satisfied_count`, `ces_favorable_count`, `score_sum`, `score_count`, `pos_mention_count`, `neu_mention_count`, `neg_mention_count`.
   - `daily_theme_rollups`: Granularity `(organization_id, bucket_date, data_source_id, data_type, theme_id)` storing additive counts plus pre-computed **Fractional NPS Attribution Sums** (`nps_pos_weight_sum`, `nps_neg_weight_sum`, `score_pos_weight_sum`, `score_neg_weight_sum`) so Impact Analysis across 12 months executes in `< 30ms` via simple `SUM()` aggregation!
   - **Fallback to Raw Partitioned Tables:** When a user filters by arbitrary custom JSONB `attributes` (e.g., `plan_tier = 'enterprise' AND country = 'DE'`) or boolean text search not covered by base rollup dimensions, the query planner transparently executes an indexed scan over monthly-partitioned `feedback_items` + `feedback_attributes` (GIN index) + `feedback_theme_mentions` (covering composite index), caching the result in `impact_analysis_cache` / FastAPI TTL cache.
2. **Two-Tier Caching & Instant Invalidation:**
   - **L1 (FastAPI In-Process LRU/TTL Cache):** `cachetools.TTLCache(maxsize=2048, ttl=120)` keyed by `sha256(org_id | allowed_spaces | endpoint | canonical_filter_json | rollup_version)`.
   - **L2 (PostgreSQL `impact_analysis_cache`):** Stores expensive custom-segment Impact Analysis and Dashboard widget snapshots with `expires_at` and `org_data_watermark`.
   - **Invalidation:** Whenever `refresh_daily_rollups` or an Observation curation/merge commits for `org_id`, PostgreSQL emits `NOTIFY org_cache_invalidate, '<org_id>'`; every FastAPI pod receives the notification over its persistent `asyncpg` listener and bumps its local `org_version[org_id]` counter instantaneously.

---

## 7. Extensible Connector & Plugin Framework (70 Native Sources)

Every native connector implements a uniform Python `BaseConnector` contract inside `backend/connectors/`:

```python
# Architectural Contract (Specification Only — Implemented in Phase 2 & Phase 9)
class BaseConnector(ABC):
    connector_key: str               # e.g., "zendesk", "qualtrics", "trustpilot", "gong"
    channel_category: ChannelCategory
    supported_data_types: list[DataType]
    auth_mode: Literal["oauth2", "api_key", "jwt", "webhook_only"]

    @abstractmethod
    async def validate_credentials(self, decrypted_creds: dict[str, Any]) -> ConnectionHealth: ...

    @abstractmethod
    async def refresh_oauth_token(self, decrypted_creds: dict[str, Any]) -> dict[str, Any]: ...

    @abstractmethod
    async def fetch_incremental(
        self,
        decrypted_creds: dict[str, Any],
        config: dict[str, Any],
        cursor: dict[str, Any] | None,
        max_items: int,
    ) -> AsyncIterator[ConnectorBatch]: ...  # yields CanonicalFeedbackPayload list + next_cursor

    @abstractmethod
    async def verify_and_parse_webhook(
        self,
        headers: dict[str, str],
        raw_body: bytes,
        webhook_secret: str,
    ) -> list[CanonicalFeedbackPayload]: ...
```

### Fault-Tolerant Ingestion Guarantees
- **Secret Protection:** OAuth2 `access_token`, `refresh_token`, API keys, and webhook signing secrets are NEVER stored in plaintext; they are stored as encrypted references via Supabase Vault (`vault.create_secret`) and decrypted strictly inside worker memory during execution.
- **Cursor Checkpointing:** After each batch of 200 items commits to `feedback_items`, `integrations.sync_cursor` is atomically updated so an interrupted sync resumes cleanly without data loss or duplicate billing.
- **Provider Rate-Limit Handling:** Shared `httpx.AsyncClient` retry transport respects `Retry-After` / `429` headers, suspends the current `connector_poll_sync` job by updating `run_after = NOW() + retry_after`, and frees the worker slot immediately.
- **Audio Call Connectors (`F-02.5`):** Download audio stream -> upload to private Supabase Storage `audio-raw/{org_id}/{feedback_id}` -> enqueue `transcribe_audio` -> Python `faster-whisper` transcribes with speaker diarization (`Customer` vs `Agent`) -> runs PII redaction -> feeds Customer utterances into standard NLP pipeline while preserving full transcript for inspection.

---

## 8. MCP (Model Context Protocol) Server Architecture

The platform exposes a standards-compliant MCP Server directly mounted onto the FastAPI application at `/mcp/v1` using Python's official MCP SDK (`mcp` Starlette/FastAPI ASGI mount):

- **Supported Transports:**
  - **Streamable HTTP** (`POST /mcp/v1`, recommended for modern Claude/ChatGPT/agent connectors).
  - **Server-Sent Events (SSE)** (`GET /mcp/v1/sse` + `POST /mcp/v1/messages` for legacy MCP clients).
- **Security & Scoping:**
  - Accepts OAuth 2.1 Bearer tokens (PKCE Authorization Code flow integrated with Supabase Auth) OR scoped Organization API Keys (`cm_mcp_...`).
  - Every MCP tool declares required scope (`mcp_read` or `mcp_act`) and inherits the token's `organization_id` and `allowed_space_ids`.
  - Free-tier orgs receive MCP JSON-RPC error `-32003 (PLAN_UPGRADE_REQUIRED)`.
- **Read vs. Act Guardrails:**
  - `mcp_read` tools are strictly read-only, execute under PostgreSQL `SET TRANSACTION READ ONLY`, enforce row caps (`max_quotes = 25`), and strip all raw PII.
  - `mcp_act` tools (`create_external_ticket`) validate idempotency keys, enforce per-token hourly rate limits (max 20 mutations/hour), and write full request/response snapshots to `mcp_audit_logs` and `audit_logs`.

---

## 9. Deployment, Observability & Disaster Recovery

### 9.1 Containerized Deployment Topology
- **React SPA:** Static Vite production build deployed to CDN / static object host with immutable hashed assets and strict Content-Security-Policy (CSP) headers.
- **FastAPI API Service:** Stateless Python 3.11+ Docker container running Gunicorn + Uvicorn workers (`WEB_CONCURRENCY = 2 * vCPU + 1`), health probes (`/health/live`, `/health/ready` verifying PostgreSQL + ChromaDB connectivity).
- **Python Worker Services:** 4 independently scalable container deployments (`ingestion-workers`, `nlp-ml-workers`, `analytics-agent-workers`, `workflow-gdpr-workers`) scaling horizontally on PostgreSQL `job_queue` depth per queue lane.
- **ChromaDB Service:** Dedicated stateful container(s) on persistent SSD/NVMe storage, isolated on private internal network (never exposed to public internet), accessed exclusively over internal mTLS/authenticated HTTP from FastAPI and Workers.

### 9.2 Observability (Python-Native Structured Telemetry)
- **Structured Logging:** `structlog` emitting newline-delimited JSON with mandatory correlation keys (`trace_id`, `request_id`, `organization_id`, `user_id`, `job_id`, `duration_ms`, `status_code`), with automatic PII scrubbing filter so customer text never leaks into application logs.
- **Distributed Tracing & Metrics:** OpenTelemetry Python SDK (`opentelemetry-instrumentation-fastapi`, `opentelemetry-instrumentation-asyncpg`, `opentelemetry-instrumentation-httpx`) exporting OTLP spans/metrics (P50/P95/P99 latency, queue lag, LLM token usage, ABSA latency, ChromaDB query latency, quota breaches).

### 9.3 Backup, Point-in-Time Recovery (PITR) & Disaster Recovery
- **Supabase PostgreSQL:** Continuous WAL archiving with Point-in-Time Recovery (PITR) down to 1-second granularity (RPO < 5 min, RTO < 30 min) plus daily encrypted logical dumps.
- **ChromaDB Recovery & Self-Healing Rebuild:**
  - Nightly `snapshot_chromadb` job archives ChromaDB persistent volume checkpoints (via consistent snapshot) to Supabase Storage `system-backups/chromadb/{date}/` (30-day retention).
  - **Zero-Data-Loss Guarantee:** PostgreSQL (`feedback_items`, `feedback_translations`, `observations`, `observation_snippets`) is ALWAYS the canonical source of truth. Even in catastrophic ChromaDB volume loss, the `reconcile_vector_store` job deterministically re-embeds and rebuilds any missing tenant collections from PostgreSQL without losing a single feedback item, theme, or Observation.
- **Dual-Write Consistency Protocol:**
  - PostgreSQL commit happens first (`vector_sync_status = 'pending'`).
  - Worker upserts to ChromaDB and updates `vector_sync_status = 'synced'`.
  - Nightly `reconcile_vector_store` job detects any `'pending'` rows > 10 minutes old or orphaned ChromaDB IDs whose PostgreSQL rows were deleted (e.g., during partial network outage) and repairs them automatically.
