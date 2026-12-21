# Master Execution & Audit Tracker (`progress.md`)

> **Document Scope:** Living project tracking ledger for implementing the Unified Customer Intelligence & VoC Platform (Chattermill Clone) from Phase 0 through Phase 10. Every deliverable links explicitly to Feature IDs in `features.md`, tables in `Database_Schema.md`, endpoints in `API_Contract.md`, screens in `UI_UX_Specs.md`, and mandatory exit gates in `Verification_Audit_QA.md`.
>
> **Status Legend:** `[ ]` Not Started | `[~]` In Progress | `[x]` Verified (Phase Gate Passed)

---

## 1. Global Project Dashboard

| Phase | Phase Name | Status | Completion % | Gate Audit Status | Audit Sign-Off | Active Blockers |
| :---: | :--- | :---: | :---: | :---: | :---: | :--- |
| **Phase 0** | Foundation, Repository Governance, Supabase Schema, RLS & CI | `[x]` | `100%` | **Gate 0 Passed (`2026-12-21`)** | Principal Eng (`8/8 pytest`, `ruff 0`) | None (React SPA deferred to Track 4 per ADR-004) |
| **Phase 1** | Multi-Tenant Auth, SSO/MFA, RBAC, Spaces & Plan/Quota Enforcement | `[ ]` | `0%` | Gate 1 Pending | — | Depends on Phase 0 |
| **Phase 2** | Unified Ingestion Engine, Native PG Queue, CSV, REST API & Webhooks | `[ ]` | `0%` | Gate 2 Pending | — | Depends on Phase 1 |
| **Phase 3** | Preprocessing Pipeline (Dedup, Translation, PII) & ChromaDB Layer | `[ ]` | `0%` | Gate 3 Pending | — | Depends on Phase 2 |
| **Phase 4** | Lyra AI Core Intelligence (Taxonomy, Hybrid ABSA & Custom Themes) | `[ ]` | `0%` | Gate 4 Pending | — | Depends on Phase 3 |
| **Phase 5** | Precision Insights Engine (Observations, Snippets & Governance) | `[ ]` | `0%` | Gate 5 Pending | — | Depends on Phase 4 |
| **Phase 6** | CX Analytics Engine, Rollups, Impact Analysis & Anomaly Detection | `[ ]` | `0%` | Gate 6 Pending | — | Depends on Phases 4–5 |
| **Phase 7** | Feedback Explorer, Dashboards, Reports, External Sharing & Exports | `[ ]` | `0%` | Gate 7 Pending | — | Depends on Phases 5–6 |
| **Phase 8** | Agentic CX Layer — Proactive Stories & Lyra Agent Copilot | `[ ]` | `0%` | Gate 8 Pending | — | Depends on Phases 5–6 |
| **Phase 9** | MCP Server, Workflows/Automations & Full 70-Connector Catalog | `[ ]` | `0%` | Gate 9 Pending | — | Depends on Phases 7–8 |
| **Phase 10** | Enterprise Hardening, GDPR Cascade Audit, Load SLOs & Launch | `[ ]` | `0%` | Gate 10 Pending | — | Depends on Phase 9 |
| **TOTAL** | **1 / 11 Phases Verified (Gate 0 Green; Ready for Track 3A)** | **`[~]`** | **`9%`** | **1 / 11 Gates** | — | — |

---

## 2. Granular Phase & Domain Checklists

### Phase 0: Foundation, Schema, RLS & CI Harness
- **Database / RLS**
  - [x] Apply extensions (`pgcrypto`, `pg_trgm`, `pg_cron`, `btree_gin`, `supabase_vault`) and shared PostgreSQL enums (`001_extensions_and_enums.sql`)
  - [x] Apply migrations for all 54 tables across Domains A–G with monthly partitioning + default partitions on `feedback_items` & `audit_logs` (`002`–`008`, 2x idempotency verified)
  - [x] Verify `trg_observation_themes_min_one` trigger on `observation_themes` (live tested)
  - [x] Enable & force RLS across all 54 tables (`app_authenticated`, `app_worker`, `009_rls_policies.sql`)
  - [x] Seed 21 canonical `permissions`, 4 system `roles`, `role_permissions`, Universal Taxonomy (`12` categories, `85` themes), and `10` `pg_cron` jobs (`010_pg_cron_and_seeds.sql`)
- **Vector Store / Infra**
  - [x] Provision persistent native `.venv` ChromaDB HTTP service (`127.0.0.1:8001`) + `ChromaVectorStoreAdapter` (`QA-SEC-02` verified live)
  - [x] Implement FastAPI app skeleton, `asyncpg` `SET LOCAL` RLS middleware, `structlog` JSON + PII scrubber, swappable `ModelRouter` (`GeminiProvider` live-verified), `/health/live`, `/health/ready`
  - [ ] Scaffold React 18 + TS + Vite + Tailwind + TanStack Query + Zustand + ECharts + `<AppShell>` (deferred to Track 4 per ADR-004)
- **Tests & Audit**
  - [x] Wire `pytest`, `httpx`, `hypothesis`, and `ruff` harnesses in `.venv` (`scripts/run_tests.ps1`, `ruff` 0 errors)
  - [x] Pass **Gate 0** (`8/8` live `pytest` passing: `test_migrations_and_schema`, `QA-SEC-01`, `QA-SEC-02`, `/health/live`, `/health/ready`, `ModelRouter`; zero leftover test data)

### Phase 1: Auth, SSO/MFA, RBAC, Spaces & Quotas
- **Backend & Security**
  - [ ] Supabase Auth JWT verification (`GET /api/v1/auth/me`) + `organizations.require_mfa` (`aal2`) guard
  - [ ] Organization provisioning (`POST /api/v1/orgs`), settings & PII policy config (`PATCH /api/v1/orgs/{id}/settings`)
  - [ ] Members invite/update/remove with Free 20-seat cap (`SEAT_LIMIT_REACHED`) & Space/Source ACLs
  - [ ] Built-in + Custom Roles 21-permission RBAC CRUD (`/api/v1/orgs/{id}/roles*`)
  - [ ] SAML 2.0 / OIDC / Okta SSO config (`/api/v1/orgs/{id}/security/sso`)
  - [ ] Scoped API Key & MCP Token issuance/revocation (`/api/v1/orgs/{id}/api-keys*`)
  - [ ] Spaces & `space_rules` CRUD + Space RLS policy verification (`/api/v1/spaces*`)
  - [ ] Plan entitlement middleware (`PLAN_UPGRADE_REQUIRED`), 90d lookback clamp (`X-Lookback-Clamped`), `rate_limit_counters` sliding-window throttle, `usage_quotas` monthly rollover `pg_cron`
  - [ ] Append-only `audit_logs` writer & query endpoint (`GET /api/v1/audit-logs`)
- **React Views**
  - [ ] Auth / SSO Callback / MFA Enrollment views
  - [ ] Space Selector, persistent Free Quota Banner & Upgrade Gate modal
  - [ ] Screen 9 Admin tabs: General, Members, Custom Roles 21-permission matrix, Spaces, Security/SSO, API Keys, Billing/Usage, Audit Logs
- **Tests & Audit**
  - [ ] Pass **Gate 1** (`QA-SEC-01` MFA/Space/Source ACLs, `QA-SEC-03` 21-permission matrix, `QA-SEC-05` seat/source/tier gates)

### Phase 2: Unified Ingestion Engine, Native PG Queue, CSV, REST API & Webhooks
- **Queue & Workers**
  - [ ] PostgreSQL `job_queue` (`SKIP LOCKED`) + `pg_notify` trigger + `job_dead_letters` + `pg_cron` 60s zombie-lease reaper
  - [ ] Python `asyncio` `AsyncJobWorker` daemon with 30s heartbeat lease renewal & exponential jitter backoff
- **Ingestion Channels**
  - [ ] `BaseConnector` ABC + Supabase Vault credential encryption + incremental cursor checkpointing
  - [ ] Implement 10 flagship native connectors (Qualtrics, Typeform, Zendesk, Intercom, Trustpilot, Apple App Store, X/Twitter, Gong, Salesforce CRM, Segment)
  - [ ] Presigned CSV/JSON uploader (`/uploads/csv/*`) with schema sniffer, column mapper, dry-run validation & error CSV export
  - [ ] Direct audio upload presign (`/uploads/audio/presign`)
  - [ ] REST Ingestion API single & batch (`/ingest/feedback`, `/ingest/feedback/batch`) with atomic `usage_quotas` 1,000/mo hard halt (`402 MONTHLY_QUOTA_EXCEEDED`)
  - [ ] Inbound Webhooks (`/webhooks/inbound/{integration_id}`) with HMAC-SHA256 & 5-min replay protection
- **React Views**
  - [ ] Screen 8 Data Sources & Integrations Hub, 70-Connector Catalog shell, 3-Step CSV Uploader Wizard, Audio Upload Modal, Sync Health Realtime tracker
- **Tests & Audit**
  - [ ] Pass **Gate 2** (`SKIP LOCKED` concurrency stress test, `QA-SEC-05` 1,000/mo hard halt & duplicate fairness, score-only ingestion, HMAC replay test)

### Phase 3: Preprocessing Pipeline & ChromaDB Vector Layer
- **Vector Store**
  - [ ] `VectorStoreAdapter` Python Protocol + `ChromaVectorStoreAdapter` (tenant hash sharding, `org_{hex}_{snippets|feedback|observations}`) + `FAISSVectorStoreAdapter` interface
  - [ ] Dual-write sync status tracker & nightly `reconcile_vector_store` self-healing worker
- **AI/ML Preprocessing**
  - [ ] Stage 1: SHA-256 exact dedup + text normalization + ChromaDB `0.97` fuzzy dedup
  - [ ] Stage 2: `faster-whisper` audio STT + speaker diarization isolating `[Customer]` turns
  - [ ] Stage 3: Local Presidio NER + Luhn/SSN/IBAN/Phone regex + `pii_allowlist` + irreversible mask vs `pgsodium` reversible vault (strictly pre-LLM/pre-embedding)
  - [ ] Stage 4: `lingua-py` 100+ language detection + ZDR English translation (`feedback_translations` dual storage)
  - [ ] Batched `BAAI/bge-m3` (1024-d L2-normalized) embedding worker
- **API & React Views**
  - [ ] `POST /api/v1/feedback/{id}/reveal-pii` (`view_pii` + `audit_logs`)
  - [ ] Original/English text toggle & audited Reveal PII modal on `FeedbackCard`
- **Tests & Audit**
  - [ ] Pass **Gate 3** (`QA-AI-06` `>= 99.5%` PII recall, `QA-AI-07` `0%` brand FP, `QA-SEC-02` ChromaDB cross-tenant isolation, vector reconciliation test)

### Phase 4: Lyra AI Core — Taxonomy, Hybrid ABSA & Custom Themes
- **AI/ML Engine**
  - [ ] Tier A deterministic `theme_rules` Boolean AST + semantic anchor matcher
  - [ ] Tier B local calibrated `BAAI/bge-m3` multi-label theme head + DeBERTa-v3 ABSA aspect-sentiment cross-encoder
  - [ ] Tier C ZDR LLM structured JSON fallback (`temperature = 0.0`, `ai_model_prompts` versioned) for borderline `0.35..0.75` & contrastive clauses
  - [ ] Historical `backfill_theme` chunked worker (exempt from monthly quota counters)
- **API & React Views**
  - [ ] Domain 6 Taxonomy/Category/Theme CRUD + Backfill trigger + Human Theme Override endpoint (`/api/v1/taxonomy*`, `/feedback/{id}/theme-mentions`)
  - [ ] Screen 6 Taxonomy Tab (`/taxonomy`) with `Category -> Theme` tree, Query Rule Editor & Realtime backfill progress
- **Tests & Audit**
  - [ ] Pass **Gate 4** (`QA-AI-01` Theme F1 `>= 0.85`, `QA-AI-02` ABSA Macro-F1 `>= 0.87`, contrastive `>= 0.83`)

### Phase 5: Precision Insights — Observations, Snippets & Governance
- **AI/ML Engine**
  - [ ] Exact verbatim snippet span extractor enforcing `normalized_text[char_start:char_end] == snippet_text` (`100%`)
  - [ ] Online incremental Observation assignment (`cosine >= 0.80`) with damped EMA centroid lock (`>= 50` snippets)
  - [ ] Micro-batch HDBSCAN Observation discovery worker respecting `do_not_reassign = TRUE` & `is_manually_curated = TRUE`
- **API & React Views**
  - [ ] Domain 7 Observation Search/Detail, Rename (`edit_observations`), Theme Link/Unlink (`422 OBSERVATION_MIN_ONE_THEME_REQUIRED`), Snippet Remove (`manage_observations` + `do_not_reassign`), Irreversible Merge (`confirmation_phrase == "MERGE"`, `observation_merge_history`, ChromaDB sync)
  - [ ] `HighlightedTextSpan` Unicode codepoint bold highlighter, Observation Slide-Over Inspector, Screen 6 Observations Tab & Irreversible Merge Modal
- **Tests & Audit**
  - [ ] Pass **Gate 5** (`QA-AI-03` 100% char offsets, `QA-AI-04` IoU `>= 0.80`, `QA-AI-05` ARI `>= 0.78`, `QA-SEC-03` curation invariants & 3-cycle non-reassignment)

### Phase 6: CX Analytics Engine, Rollups, Impact Analysis & Anomaly Detection
- **Database & Analytics Engine**
  - [ ] Incremental `refresh_daily_rollups` worker (`daily_metric_rollups`, `daily_theme_rollups` with fractional NPS & Score weights, `NOTIFY org_cache_invalidate`)
  - [ ] FastAPI L1 `TTLCache` + `LISTEN` invalidator + `impact_analysis_cache`
  - [ ] Core Metrics (NPS, CSAT, CES, Average Score + `422 SINGLE_DATA_TYPE_REQUIRED`, Volume) & Proprietary Metrics (Net Sentiment, Sentiment Distribution, Positivity/Negativity Index) + PoP Welch/Z-test significance
  - [ ] Exact 200-Point Impact Analysis engine (NPS, Net Sentiment) & $[S_{\min}, S_{\max}]$ Average Score decomposition + PoP impact shift
  - [ ] Hourly seasonal weekday EWMA + MAD Modified Z-Score Anomaly Detector (`n >= 15` guard, 4 severity tiers)
- **API & React Views**
  - [ ] Domain 8 Analytics & Impact endpoints (`/analytics/metrics`, `/analytics/timeseries`, `/analytics/impact`, `/analytics/themes-breakdown`) + Domain 9 Anomalies (`/anomalies*`)
  - [ ] Screen 4 Analytics & Impact Analysis Studio (ECharts Diverging Impact Chart, Average Score Single Data-Type banner, 200-pt footer) & Screen 7 Anomaly Center (`/anomalies`)
- **Tests & Audit**
  - [ ] Pass **Gate 6** (`QA-MATH-01`..`QA-MATH-07`, 1,000-run Hypothesis conservation fuzzing, rollup-vs-raw equivalence `< 1e-6`, `< 450ms` Impact P95)

### Phase 7: Feedback Explorer, Dashboards, Reports, Sharing & Exports
- **Backend**
  - [ ] Boolean Query DSL recursive-descent AST compiler -> parameterized `tsquery`
  - [ ] Hybrid ChromaDB + PostgreSQL FTS Reciprocal Rank Fusion (RRF) search with PG RLS intersection (`POST /api/v1/feedback/search`)
  - [ ] Instant Click-to-Generate AI Summary SSE endpoint (`POST /api/v1/feedback/summarize`)
  - [ ] Domain 12 Reports (9 chart types), Dashboards (12-col grid + global filter overrides), External Share Links (passcode/expiry/zero-PII), async CSV & WeasyPrint PDF export workers -> Supabase Storage signed URLs
- **React Views**
  - [ ] Screen 3 Feedback Explorer (`/feedback` with `UnifiedFilterBar`, Boolean DSL editor, Hybrid toggle, virtualized feed, Instant Summary SSE drawer)
  - [ ] Screen 5 Report Builder, Drag-and-Drop Dashboard Canvas, Share Modal, Realtime Export Toasts, and `/shared/:token` Public View
- **Tests & Audit**
  - [ ] Pass **Gate 7** (Boolean AST fuzzing, Hybrid search `< 300ms`, External Share zero-PII audit, CSV/PDF export & Dashboard Playwright E2E)

### Phase 8: Agentic CX Layer — Proactive Stories & Lyra Agent Copilot
- **AI/ML & Backend**
  - [ ] Autonomous `ProactiveStoriesAgent` (`top_issues`, `top_praises`, `growing_issues`, `feature_requests`) + MMR diverse quote selector + `pg_cron` weekly/quarterly schedules
  - [ ] `LyraAgentOrchestrator` (7 structured internal tools + deterministic Metric & Quote Citation Verifier Gate with 2-retry repair + Pydantic `ArtifactSpec` builder + action confirmation pause)
  - [ ] Domain 10 Stories API (`/stories*`), Domain 11 Lyra Conversations SSE streaming API, Artifacts API, Slack & Microsoft Teams bot webhooks
- **React Views**
  - [ ] Screen 1 Proactive Insights Homepage (`/insights` Space switcher, 4 Story cards, 4-section drill-down drawer, "Ask Lyra" handoff)
  - [ ] Screen 2 Lyra Agent Workspace (`/lyra` split-pane streaming chat + Interactive Artifact canvas + clickable `[Q1]` chips + Action Confirmation card)
- **Tests & Audit**
  - [ ] Pass **Gate 8** (`QA-AI-08` 100% quote grounding, `QA-AI-09` 100% metric grounding, `QA-AI-10` 0% prompt injection hijack, 4-Story E2E)

### Phase 9: MCP Server, Workflows/Automations & Full 70-Connector Catalog
- **MCP Server**
  - [ ] Mount FastAPI MCP Server at `/mcp/v1` (Streamable HTTP + SSE) with OAuth2/`cm_mcp_*` auth & Space ACLs
  - [ ] Implement all 7 MCP tools (`list_spaces`, `get_metrics`, `run_impact_analysis`, `search_observations`, `get_verbatim_quotes`, `summarize_theme`, `create_external_ticket`) + `mcp_audit_logs`
- **Workflows & Connectors**
  - [ ] Domain 13 Workflows CRUD, cron digest & anomaly/threshold evaluators, cooldown deduplication, Email/Slack/Teams/Jira/Linear/HMAC-Webhook dispatchers
  - [ ] Expand remaining 60 native connectors (Surveys 3, Support 13, Reviews 16, Social 9, Voice 9, CRM/Analytics 10 = **70 total**) on `BaseConnector` mixins
- **React Views**
  - [ ] Screen 7 Workflows Studio (`/workflows`), Jira/Linear ticket creation modal, full 70-Connector Catalog UX, MCP Audit Logs viewer
- **Tests & Audit**
  - [ ] Pass **Gate 9** (MCP protocol & `mcp_read`/`mcp_act` scope tests, workflow cooldown/action contract tests, 70-connector schema/cursor contract suite)

### Phase 10: Enterprise Hardening, GDPR Cascade Audit, Load SLOs & Launch
- **Compliance & DR**
  - [ ] `execute_gdpr_erasure` multi-store cascade worker (ChromaDB verify-zero + Storage + PG cascade + Observation/Rollup recompute + SHA-256 certificate)
  - [ ] AI Governance Overview API (`/governance/ai-overview`), GDPR Console (`/admin/gdpr`), AI Governance Console (`/admin/governance`)
  - [ ] ChromaDB nightly snapshot to Supabase Storage + verified DR restore/rebuild drill
- **Scale & Launch Certification**
  - [ ] Run `QA-SEC-04` GDPR zero-footprint audit + full `QA-SEC-01..05` security re-audit
  - [ ] Run 5M-row `locust` benchmark certifying all P50/P95/P99 latency & throughput SLOs
  - [ ] Complete WCAG 2.1 AA axe-core check + full Playwright Free & Enterprise regression suite
  - [ ] Pass **Gate 10 (Production Launch Sign-Off)**

---

## 3. Feature Parity Coverage Tracker (All 48 Canonical Feature IDs)

| Feature ID | Feature Name | Backing Tables (`Database_Schema.md`) | Endpoints / MCP (`API_Contract.md`) | UI Screen (`UI_UX_Specs.md`) | Target Phase | QA Suite (`Verification_Audit_QA.md`) | Status |
| :--- | :--- | :--- | :--- | :--- | :---: | :--- | :---: |
| `F-01.1` | Free Tier Entitlements | `plan_subscriptions`, `usage_quotas` | `GET /orgs/{id}/billing/usage` | Screen 9 (`/admin/billing`) | Phase 1 | `QA-SEC-05` | `[ ]` |
| `F-01.2` | Paid / Enterprise Entitlements | `plan_subscriptions`, `organizations` | `POST /orgs/{id}/billing/upgrade-request` | Screen 9 (`/admin/billing`) | Phase 1 | `QA-SEC-05` | `[ ]` |
| `F-01.3` | Monthly Quota Enforcement | `usage_quotas`, `feedback_items` | `POST /ingest/*`, `/uploads/csv/*/commit` | Global Quota Banner + Screen 9 | Phase 2 | `QA-SEC-05` | `[ ]` |
| `F-01.4` | Feature, Channel & Seat Gates | `plan_subscriptions`, `organization_members`, `data_sources` | Middleware across all routes | Route `EntitlementGate` + Modals | Phase 1 | `QA-SEC-05` | `[ ]` |
| `F-02.1` | Survey Connectors (5) | `data_sources`, `integrations`, `connector_sync_runs` | `/data-sources/integrations`, `/connectors/catalog` | Screen 8 (`/integrations`) | Phase 2 / 9 | Gate 2 & 9 | `[ ]` |
| `F-02.2` | Support & Live Chat Connectors (15) | `data_sources`, `integrations`, `connector_sync_runs` | `/data-sources/integrations`, `/connectors/catalog` | Screen 8 (`/integrations`) | Phase 2 / 9 | Gate 2 & 9 | `[ ]` |
| `F-02.3` | Product & App Review Connectors (18) | `data_sources`, `integrations`, `connector_sync_runs` | `/data-sources/integrations`, `/connectors/catalog` | Screen 8 (`/integrations`) | Phase 2 / 9 | Gate 2 & 9 | `[ ]` |
| `F-02.4` | Social & Community Connectors (10) | `data_sources`, `integrations`, `connector_sync_runs` | `/data-sources/integrations`, `/connectors/catalog` | Screen 8 (`/integrations`) | Phase 2 / 9 | Gate 2 & 9 | `[ ]` |
| `F-02.5` | Call Transcripts & Voice (10 + Upload) | `data_sources`, `integrations`, `feedback_items` | `/uploads/audio/presign`, `/data-sources/*` | Screen 8 (Audio Modal) | Phase 2 / 3 / 9 | Gate 3 & 9 | `[ ]` |
| `F-02.6` | CRM, Analytics & Engagement (12) | `data_sources`, `integrations`, `feedback_attributes` | `/data-sources/integrations`, `/connectors/catalog` | Screen 8 (`/integrations`) | Phase 2 / 9 | Gate 2 & 9 | `[ ]` |
| `F-02.7` | Bulk CSV & JSON Uploader | `connector_sync_runs`, `feedback_items`, `attribute_definitions` | `/uploads/csv/{presign,preview,commit}` | Screen 8 (3-Step CSV Wizard) | Phase 2 | Gate 2, `QA-SEC-05` | `[ ]` |
| `F-02.8` | REST Ingestion API | `api_keys`, `feedback_items`, `feedback_attributes` | `POST /ingest/feedback`, `/ingest/feedback/batch` | Screen 9 (`/admin/api-keys`) | Phase 2 | Gate 2, `QA-SEC-05` | `[ ]` |
| `F-02.9` | Inbound Webhooks | `webhook_events`, `integrations`, `job_queue` | `POST /webhooks/inbound/{integration_id}` | Screen 8 (`/integrations`) | Phase 2 | Gate 2 | `[ ]` |
| `F-03.1` | Exact & Fuzzy Deduplication | `feedback_items`, Chroma `feedback` | Ingestion & NLP worker pipeline | Screen 3 (Filter toggle) | Phase 3 | Gate 3, `QA-SEC-05` | `[ ]` |
| `F-03.2` | Text Normalization | `feedback_items` | NLP worker Stage 1 | Screen 3 (`FeedbackCard`) | Phase 3 | Gate 3 | `[ ]` |
| `F-03.3` | 100+ Language Detection & Translation | `feedback_items`, `feedback_translations` | `GET /feedback/{id}`, `POST /feedback/search` | Screen 3 (Original/EN toggle) | Phase 3 | Gate 3 | `[ ]` |
| `F-03.4` | Automated PII Detection & Redaction | `feedback_pii_redactions`, `organizations`, `audit_logs` | `POST /feedback/{id}/reveal-pii`, `PATCH /orgs/{id}/settings` | Screen 3 + Screen 9 Security | Phase 3 | `QA-AI-06`, `QA-AI-07`, `QA-SEC-01` | `[ ]` |
| `F-04.1` | Hierarchical Taxonomy | `taxonomy_versions`, `categories`, `themes` | `GET /taxonomy`, `POST /taxonomy/categories` | Screen 6 (`/taxonomy`) | Phase 4 | `QA-AI-01` | `[ ]` |
| `F-04.2` | Multi-Label Themes, Rules & Backfill | `themes`, `theme_rules`, `feedback_theme_mentions`, `job_queue` | `/taxonomy/themes*`, `/taxonomy/themes/{id}/backfill` | Screen 6 (`/taxonomy`) | Phase 4 | `QA-AI-01`, Gate 4 | `[ ]` |
| `F-04.3` | Aspect-Based Sentiment (ABSA) | `feedback_theme_mentions` | `POST /feedback/search`, `POST /analytics/*` | Screen 3 & Screen 4 | Phase 4 | `QA-AI-02` | `[ ]` |
| `F-04.4` | Observations Auto-Clustering | `observations`, `observation_themes`, Chroma `observations` | `POST /observations/search`, `GET /observations/{id}` | Screen 6 (`/observations`) | Phase 5 | `QA-AI-05` | `[ ]` |
| `F-04.5` | Verbatim Snippets & Highlighting | `observation_snippets`, Chroma `snippets` | `POST /feedback/search`, `GET /observations/{id}` | Screen 3 & Observation Drawer | Phase 5 | `QA-AI-03`, `QA-AI-04` | `[ ]` |
| `F-04.6` | Observation Curation & Merge | `observations`, `observation_themes`, `observation_snippets`, `observation_merge_history` | `PATCH /observations/{id}`, `/themes*`, `/snippets/*`, `POST /observations/merge` | Screen 6 & Slide-Over Drawer | Phase 5 | `QA-SEC-03` | `[ ]` |
| `F-05.1` | Core CX Metrics + Avg Score Guard | `daily_metric_rollups`, `feedback_items` | `POST /analytics/metrics`, `/analytics/timeseries` | Screen 4 (`/analytics`) | Phase 6 | `QA-MATH-01..03` | `[ ]` |
| `F-05.2` | Proprietary Sentiment Metrics | `daily_metric_rollups`, `daily_theme_rollups` | `POST /analytics/metrics`, `/analytics/themes-breakdown` | Screen 4 (`/analytics`) | Phase 6 | `QA-MATH-04` | `[ ]` |
| `F-05.3` | Period-over-Period Comparison | `daily_metric_rollups`, `daily_theme_rollups` | `compare_mode` on `/analytics/*` | Screen 4 (`/analytics`) | Phase 6 | `QA-MATH-01..06` | `[ ]` |
| `F-05.4` | Impact Analysis (200-Pt Decomposition) | `daily_theme_rollups`, `impact_analysis_cache` | `POST /analytics/impact`, MCP `run_impact_analysis` | Screen 4 (`/analytics/impact`) | Phase 6 | `QA-MATH-05`, `QA-MATH-06` | `[ ]` |
| `F-05.5` | Real-Time Statistical Anomaly Detection | `anomalies`, `daily_metric_rollups`, `daily_theme_rollups` | `GET /anomalies*`, `PATCH /anomalies/{id}` | Screen 7 (`/anomalies`) | Phase 6 | `QA-MATH-07` | `[ ]` |
| `F-06.1` | Spaces (Scoped Workspaces) | `spaces`, `space_rules`, `space_members` | `/spaces*` | Global Switcher + Screen 9 | Phase 1 | `QA-SEC-01` | `[ ]` |
| `F-06.2` | Proactive Insights & 4 Story Types | `proactive_stories`, `story_observations` | `GET /stories*`, `PATCH /stories/{id}/pin` | Screen 1 (`/insights`) | Phase 8 | Gate 8, `QA-AI-08..09` | `[ ]` |
| `F-06.3` | Lyra Agent Copilot, Artifacts & Bots | `lyra_conversations`, `lyra_messages`, `lyra_artifacts` | `/lyra/*`, `/bots/{slack,teams}/*` | Screen 2 (`/lyra`) | Phase 8 | `QA-AI-08..10` | `[ ]` |
| `F-06.4` | MCP Server (7 Structured Tools) | `api_keys`, `mcp_audit_logs` | `/mcp/v1` (7 canonical tools) | Screen 9 (`/admin/api-keys`, `/governance`) | Phase 9 | `QA-SEC-03`, Gate 9 | `[ ]` |
| `F-07.1` | Unified Filter Bar & Boolean DSL | `feedback_items`, `feedback_attributes`, `attribute_definitions` | `FilterDSL` across all query endpoints | `UnifiedFilterBar` (All Screens) | Phase 7 | Gate 7 | `[ ]` |
| `F-07.2` | Hybrid Semantic & Full-Text Search | `feedback_items.search_tsv`, Chroma `feedback`/`snippets` | `POST /feedback/search` (`search_mode`) | Screen 3 (`/feedback`) | Phase 7 | `QA-SEC-02`, Gate 7 | `[ ]` |
| `F-07.3` | Feedback Feed & Slide-Over Inspector | `feedback_items`, `observation_snippets`, `observations` | `POST /feedback/search`, `GET /feedback/{id}` | Screen 3 (`/feedback`) | Phase 7 | Gate 7 | `[ ]` |
| `F-07.4` | Instant Click-to-Generate AI Summaries | `observations`, `observation_snippets` | `POST /feedback/summarize` (SSE) | Screen 3 (Summary Drawer) | Phase 7 | `QA-AI-08`, Gate 7 | `[ ]` |
| `F-08.1` | Custom Report Builder (9 Chart Types) | `reports` | `/reports*` | Screen 5 (`/reports`) | Phase 7 | Gate 7 | `[ ]` |
| `F-08.2` | Drag-and-Drop Dashboards | `dashboards`, `dashboard_widgets` | `/dashboards*`, `PUT /dashboards/{id}/layout` | Screen 5 (`/dashboards/:id`) | Phase 7 | Gate 7 | `[ ]` |
| `F-08.3` | Internal & External Read-Only Sharing | `share_links` | `/share-links*`, `GET /public/shared/{token}` | Screen 5 + `/shared/:token` | Phase 7 | `QA-SEC-03` | `[ ]` |
| `F-08.4` | Async CSV & PDF Exports | `export_jobs`, Supabase Storage `exports/` | `POST /exports`, `GET /exports/{id}` | Screen 3, 4, 5 (Export Toasts) | Phase 7 | Gate 7 | `[ ]` |
| `F-09.1` | Scheduled Report & Story Digests | `workflows`, `workflow_runs`, `alert_subscriptions` | `/workflows*`, `PUT /alert-subscriptions` | Screen 7 (`/workflows`) | Phase 9 | Gate 9 | `[ ]` |
| `F-09.2` | Anomaly & Threshold Alerting Rules | `workflows`, `workflow_runs`, `anomalies` | `/workflows*`, `POST /workflows/{id}/test` | Screen 7 (`/workflows`) | Phase 9 | Gate 9 | `[ ]` |
| `F-09.3` | Jira, Linear & Outbound Webhooks | `workflows`, `workflow_runs`, `observations`, `anomalies` | `POST /integrations/tickets`, `/workflows*` | Screen 6, 7 & Lyra Action Card | Phase 9 | Gate 9 | `[ ]` |
| `F-10.1` | Multi-Tenant Orgs, SSO & 2FA/MFA | `organizations`, `users`, `organization_members` | `/auth/me`, `PUT /orgs/{id}/security/sso` | Screen 9 (`/admin/security`) | Phase 1 | `QA-SEC-01` | `[ ]` |
| `F-10.2` | Granular RBAC & Data Permissions | `roles`, `permissions`, `role_permissions`, `space_members` | `/orgs/{id}/roles*`, `/orgs/{id}/members*` | Screen 9 (`/admin/roles`, `/members`) | Phase 1 | `QA-SEC-01`, `QA-SEC-03` | `[ ]` |
| `F-10.3` | GDPR / CCPA Cascade Erasure | `gdpr_deletion_requests`, all feedback/vector/storage stores | `/gdpr/erasure-requests*` | Screen 9 (`/admin/gdpr`) | Phase 10 | `QA-SEC-04` | `[ ]` |
| `F-10.4` | Immutable Audit Logs | `audit_logs`, `mcp_audit_logs` | `GET /audit-logs`, `GET /governance/mcp-logs` | Screen 9 (`/admin/audit`) | Phase 1 / 9 | `QA-SEC-01` | `[ ]` |
| `F-10.5` | Insight & AI Governance (ISO 42001) | `taxonomy_versions`, `ai_model_prompts`, `feedback_theme_mentions` | `GET /governance/ai-overview` | Screen 9 (`/admin/governance`) | Phase 4 / 10 | `QA-AI-01..10`, Gate 10 | `[ ]` |

---

## 4. Architectural Change Log

| Date (UTC) | Change ID | Affected Document(s) | Decision / Change Summary | Approved By |
| :--- | :---: | :--- | :--- | :--- |
| `2026-12-20` | `ADR-001` | `Architecture.md`, `Database_Schema.md` | Selected **ChromaDB (Client-Server HTTP Mode)** over FAISS (4.50 vs 2.15 weighted score) behind swappable `VectorStoreAdapter` Python Protocol. | Principal Architect |
| `2026-12-20` | `ADR-002` | `Database_Schema.md`, `Architecture.md` | Adopted monthly `RANGE (created_at)` partitioning on `feedback_items` & `audit_logs` with composite FKs `(feedback_id, feedback_created_at)` and native PostgreSQL `SKIP LOCKED` job queue + `pg_cron`. | Principal Architect |
| `2026-12-20` | `ADR-003` | `AI_ML_Pipeline.md`, `Verification_Audit_QA.md` | Formalized exact 200-point Impact Analysis conservation decomposition for NPS (fractional multi-theme weighting) & Net Sentiment with independent dual-sentiment evaluation. | Staff AI/ML Engineer |
| `2026-12-21` | `ADR-004` | `Architecture.md`, `plan.md`, `progress.md` | Adopted Layered Execution Order (Track 1+2 Foundation/DB/Vector -> Track 3 Backend/AI/MCP -> Track 4 React SPA), No-Docker native Windows `.venv` ChromaDB HTTP (`127.0.0.1:8001`), live Cloud Supabase PostgreSQL, and provider-agnostic `ModelRouter` defaulting to `GeminiProvider` via `.env`. | Principal Systems Engineer |

---

## 5. Phase-Gate Audit Sign-Off Log

| Gate | Target Phase | Date Verified (UTC) | Security Suite (`QA-SEC`) | Math Suite (`QA-MATH`) | AI Evals (`QA-AI`) | Perf / E2E | Auditor Sign-Off | Notes / Exceptions |
| :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| Gate 0 | Phase 0 | `2026-12-21` | `PASS (QA-SEC-01 & 02)` | `N/A` | `Smoke PASS (Gemini)` | `PASS (8/8, 0 warn)` | `Verified (Principal Eng)` | All 54/54 tables + 54/54 ENABLE/FORCE RLS + 10 pg_cron jobs + 2x idempotent migrations + live ChromaDB & Gemini verified; React SPA deferred to Track 4 (ADR-004). |
| Gate 1 | Phase 1 | `Pending` | `—` | `N/A` | `N/A` | `—` | `Pending` | |
| Gate 2 | Phase 2 | `Pending` | `—` | `N/A` | `N/A` | `—` | `Pending` | |
| Gate 3 | Phase 3 | `Pending` | `—` | `N/A` | `—` | `—` | `Pending` | |
| Gate 4 | Phase 4 | `Pending` | `—` | `N/A` | `—` | `—` | `Pending` | |
| Gate 5 | Phase 5 | `Pending` | `—` | `N/A` | `—` | `—` | `Pending` | |
| Gate 6 | Phase 6 | `Pending` | `—` | `—` | `N/A` | `—` | `Pending` | |
| Gate 7 | Phase 7 | `Pending` | `—` | `N/A` | `—` | `—` | `Pending` | |
| Gate 8 | Phase 8 | `Pending` | `—` | `N/A` | `—` | `—` | `Pending` | |
| Gate 9 | Phase 9 | `Pending` | `—` | `N/A` | `N/A` | `—` | `Pending` | |
| Gate 10 | Phase 10 | `Pending` | `—` | `—` | `—` | `—` | `Pending` | |
