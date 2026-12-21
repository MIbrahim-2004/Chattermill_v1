# Step-by-Step Phased Implementation Roadmap (`plan.md`)

> **Document Scope:** Complete, dependency-ordered execution plan from Phase 0 through Phase 10 to implement the entire Chattermill clone strictly on the locked stack (**Python 3.11+ / FastAPI / React / ChromaDB / Supabase**). Every phase links exact Feature IDs, PostgreSQL tables, API endpoints, ordered engineering tasks, phase-specific risks, and mandatory Verification Gates.
>
> **Cross-References:** [features.md](./features.md) | [Architecture.md](./Architecture.md) | [Database_Schema.md](./Database_Schema.md) | [API_Contract.md](./API_Contract.md) | [AI_ML_Pipeline.md](./AI_ML_Pipeline.md) | [UI_UX_Specs.md](./UI_UX_Specs.md) | [Verification_Audit_QA.md](./Verification_Audit_QA.md) | [progress.md](./progress.md)

---

## 1. Phase Dependency Graph (DAG)

```mermaid
flowchart LR
    P0["Phase 0: Foundation, Schema, RLS & CI"] --> P1["Phase 1: Auth, SSO/MFA, RBAC, Spaces & Quotas"]
    P1 --> P2["Phase 2: Unified Ingestion, PG Queue, CSV, API & Webhooks"]
    P2 --> P3["Phase 3: Preprocessing, Translation, PII & ChromaDB"]
    P3 --> P4["Phase 4: Lyra Taxonomy, Hybrid ABSA & Custom Themes"]
    P4 --> P5["Phase 5: Observations Clustering, Snippets & Curation"]
    P4 --> P6["Phase 6: CX Analytics, Rollups, Impact & Anomalies"]
    P5 --> P6
    P5 --> P7["Phase 7: Explorer, Dashboards, Reports, Sharing & Exports"]
    P6 --> P7
    P5 --> P8["Phase 8: Proactive Stories & Lyra Agent Copilot"]
    P6 --> P8
    P7 --> P9["Phase 9: MCP Server, Workflows & Full 70-Connector Catalog"]
    P8 --> P9
    P9 --> P10["Phase 10: Enterprise Hardening, GDPR Audit, Load SLOs & Launch"]
```

---

## 2. Detailed Phase-by-Phase Blueprints (Phases 0–10)

### Phase 0: Foundation, Repository Governance, Supabase Schema, RLS & CI Harness
- **Objective:** Establish the monorepo structure, Dockerized local dev stack (Supabase local CLI + ChromaDB HTTP container + Python FastAPI + React Vite), apply all 54 PostgreSQL tables with partitioning/indexes/triggers/RLS, seed global permissions/roles/universal taxonomy, and wire automated CI pipelines.
- **Scope:** Core platform baseline supporting all `F-01`–`F-10`.
  - **Tables:** All 54 tables (`Database_Schema.md` Section 3), extensions (`pgcrypto`, `pg_trgm`, `pg_cron`, `btree_gin`, `supabase_vault`), enums, `trg_observation_themes_min_one`, partition helper functions, and baseline RLS policies (`app_authenticated`, `app_worker`).
  - **Endpoints:** `GET /health/live`, `GET /health/ready`.
- **Prerequisites:** None.
- **Ordered Tasks:**
  1. **Database/Vector:** Author versioned SQL migrations (`001_extensions_enums.sql` .. `010_rls_and_pg_cron.sql`) for all 54 tables, monthly partitions on `feedback_items` and `audit_logs`, seed 21 `permissions`, 4 system `roles`, `role_permissions`, and Universal Taxonomy (`taxonomy_versions`, `categories`, `themes`). Configure ChromaDB HTTP service container with persistent volume.
  2. **Backend:** Initialize FastAPI async app factory, Pydantic v2 settings loader, `asyncpg` pool with transaction-scoped `SET LOCAL` RLS helper, `structlog` JSON logger with PII scrubber, OpenTelemetry Python SDK instrumentation, and `health` probes.
  3. **Frontend:** Initialize React 18 + TypeScript (strict) + Vite + TailwindCSS + TanStack Query + Zustand + React Router + `@supabase/supabase-js` + ECharts wrapper + `<AppShell>` skeleton.
  4. **Tests:** Build `pytest` + `httpx` + ephemeral Supabase Postgres + ChromaDB fixtures; implement `QA-SEC-01` baseline 54-table RLS penetration harness; configure Vitest + Playwright CI runners.
- **Risks & Mitigation:**
  - *Risk:* Partitioned `feedback_items` FK mismatches during migration. *Mitigation:* Enforce composite `(feedback_id, feedback_created_at)` FKs on all 5 child tables and verify clean migration replay in CI.
- **Definition of Done & Gate:** **Gate 0** (`Verification_Audit_QA.md` §6) — all 54 tables migrate cleanly from zero state, `QA-SEC-01` baseline passes 100%, `/health/ready` confirms Postgres + ChromaDB connectivity.

---

### Phase 1: Multi-Tenant Auth, SSO/MFA, RBAC, Spaces & Plan/Quota Enforcement
- **Objective:** Deliver production multi-tenant identity, SSO/MFA, granular 21-permission RBAC, Space/Source data permissions, Free vs. Enterprise entitlement middleware, and monthly quota accounting.
- **Scope:** `F-01.1`, `F-01.2`, `F-01.3`, `F-01.4`, `F-06.1`, `F-10.1`, `F-10.2`, `F-10.4`.
  - **Tables:** `organizations`, `plan_subscriptions`, `usage_quotas`, `users`, `organization_members`, `roles`, `permissions`, `role_permissions`, `spaces`, `space_rules`, `space_members`, `api_keys`, `audit_logs`, `rate_limit_counters`.
  - **Endpoints:** All Domain 1 (`/auth/me`, `/orgs/*/members*`, `/orgs/*/roles*`, `/orgs/*/security/sso`, `/orgs/*/api-keys*`), Domain 2 (`/orgs`, `/orgs/*/settings`, `/orgs/*/billing/*`), Domain 3 (`/spaces*`), and `/audit-logs`.
- **Prerequisites:** Gate 0 passed.
- **Ordered Tasks:**
  1. **Database/Vector:** Finalize Space-scoped RLS (`stories_space_isolation`, `spaces`, `space_members`), Data Source ACL RLS (`app.allowed_source_ids`), immutable `audit_logs` policies, and `pg_cron` `monthly_quota_rollover`.
  2. **Backend:** Build `AuthContext` JWT/API-key dependency, MFA (`aal2`) guard, `require_permission(...)` & `require_entitlement(...)` decorators, atomic `usage_quotas` reservation service, Seat/Source/Lookback guardrails, Space filter compiler, SAML/OIDC SSO settings endpoint, and Audit Logger service.
  3. **Frontend:** Build Login/Signup/MFA/SSO flows, Space Switcher in `<AppShell>`, persistent Free-tier Quota Banner & Upgrade Gate modal, and Admin screens (`/admin/general`, `/admin/members`, `/admin/roles`, `/admin/spaces`, `/admin/security`, `/admin/api-keys`, `/admin/billing`, `/admin/audit`).
  4. **Tests:** Execute `QA-SEC-01` (MFA + Space/Source ACLs), `QA-SEC-03` (21-permission RBAC matrix), `QA-SEC-05` (20-seat cap, 1-source cap, 90d lookback clamp, Free entitlement gates), and Playwright auth/admin E2E.
- **Risks & Mitigation:**
  - *Risk:* Stale JWT role claims after admin revokes a user. *Mitigation:* Resolve `organization_members` status and permissions from PostgreSQL (L1-cached 30s with `NOTIFY` invalidation on role mutation) rather than trusting stale JWT custom claims alone.
- **Definition of Done & Gate:** **Gate 1** — 100% pass on `QA-SEC-01`, RBAC matrix, and Free/Enterprise tier gating.

---

### Phase 2: Unified Ingestion Engine, Native PG Job Queue, CSV Uploader, REST API & Webhooks
- **Objective:** Build the zero-broker PostgreSQL `SKIP LOCKED` async worker runtime, CSV/JSON upload pipeline, REST Ingestion API, HMAC-verified Inbound Webhooks, and the initial Tier-1 native connector wave (10 flagship connectors spanning all 6 categories).
- **Scope:** `F-02.1`, `F-02.2`, `F-02.3`, `F-02.4`, `F-02.5`, `F-02.6`, `F-02.7`, `F-02.8`, `F-02.9` (core framework + 10 flagship connectors: Qualtrics, Typeform, Zendesk, Intercom, Trustpilot, Apple App Store, X/Twitter, Gong, Salesforce CRM, Segment; remaining 60 completed in Phase 9), `F-01.3` (1,000/mo hard halt).
  - **Tables:** `data_sources`, `integrations`, `connector_sync_runs`, `webhook_events`, `job_queue`, `job_dead_letters`, `feedback_items`, `feedback_attributes`, `attribute_definitions`.
  - **Endpoints:** All Domain 4 (`/connectors/catalog`, `/data-sources*`, `/uploads/csv/*`, `/uploads/audio/presign`, `/ingest/feedback*`, `/webhooks/inbound/{integration_id}`).
- **Prerequisites:** Gate 1 passed.
- **Ordered Tasks:**
  1. **Database/Vector:** Enable `job_queue` `AFTER INSERT` `pg_notify` trigger, `pg_cron` `reap_stale_job_leases` & `schedule_connector_polls`, and Supabase Storage bucket RLS (`raw-imports/`, `audio-raw/`).
  2. **Backend:** Implement `AsyncJobWorker` daemon (`SKIP LOCKED` claim, 30s heartbeat lease extension, exponential jitter backoff, dead-letter move); implement `BaseConnector` ABC + Supabase Vault credential store + 10 flagship connectors; implement CSV schema sniffer/mapper/validator/chunked importer, REST single/batch ingestion with atomic `usage_quotas` 1,000/mo hard stop, and HMAC webhook verifier.
  3. **Frontend:** Build Screen 8 (`/integrations`, `/integrations/catalog`, 3-step `/integrations/csv-upload` wizard, direct audio upload modal, Sync Health & downloadable error-CSV drawer) wired to Supabase Realtime `connector_sync_runs` & `usage_quotas`.
  4. **Tests:** `SKIP LOCKED` 20-worker concurrency & crash-lease-reaper tests, `QA-SEC-05` 1,000/mo hard-halt + duplicate-fairness test, score-only feedback ingestion test, HMAC replay rejection test, Playwright CSV wizard E2E.
- **Risks & Mitigation:**
  - *Risk:* Large 250 MB CSV upload timing out FastAPI worker. *Mitigation:* Direct browser-to-Supabase Storage presigned upload + streaming line-by-line chunked `parse_csv_import` worker with cursor checkpointing.
- **Definition of Done & Gate:** **Gate 2** — zero double-claimed jobs under concurrency, Free tier cleanly halts at 1,000 items with zero extra processing, all 4 ingestion pathways (CSV, REST, Webhook, Connectors) persist canonical `feedback_items`.

---

### Phase 3: Data Preprocessing Pipeline (Dedup, Translation, PII Redaction) & ChromaDB Vector Layer
- **Objective:** Implement the privacy-first preprocessing pipeline (exact/fuzzy dedup, audio `faster-whisper` transcription, Presidio/NER+regex PII redaction BEFORE external calls, 100+ language translation) and the `VectorStoreAdapter` + ChromaDB multi-tenant vector layer with dual-write reconciliation.
- **Scope:** `F-03.1`, `F-03.2`, `F-03.3`, `F-03.4`, `F-02.5` (STT).
  - **Tables:** `feedback_items`, `feedback_translations`, `feedback_pii_redactions`.
  - **Vector Collections:** `org_{hex}_feedback`, `org_{hex}_snippets`, `org_{hex}_observations`.
  - **Endpoints:** `POST /api/v1/feedback/{feedback_id}/reveal-pii`.
- **Prerequisites:** Gate 2 passed.
- **Ordered Tasks:**
  1. **Database/Vector:** Implement `VectorStoreAdapter` Python Protocol + `ChromaVectorStoreAdapter` (tenant hash sharding, `org_{hex}_*` collections, scalar metadata enforcement) + `FAISSVectorStoreAdapter` interface spec; wire `pg_cron` `nightly_vector_reconcile`.
  2. **AI Pipeline:** Implement Stage 1 normalization/SHA-256 exact dedup + ChromaDB `0.97` fuzzy dedup; Stage 2 `faster-whisper` + speaker diarization (`[Customer]` turn isolation); Stage 3 Presidio + Luhn/SSN/IBAN/Phone regex + `pii_allowlist` + irreversible vs `pgsodium` reversible vault; Stage 4 `lingua-py` 100+ language detector + ZDR English translation (`ModelRouter`); `BAAI/bge-m3` batched embedding service.
  3. **Backend:** Implement `POST /feedback/{id}/reveal-pii` (`view_pii` + `reversible_vault` + `audit_logs`) and `reconcile_vector_store` self-healing worker.
  4. **Frontend:** Add `Original / English` toggle, PII redaction badges, and audited `"Reveal PII"` modal to `FeedbackCard`.
  5. **Tests:** Run `QA-AI-06` (`>= 99.5%` PII recall, `100%` high-risk), `QA-AI-07` (`0%` brand allowlist false positives), `QA-SEC-02` ChromaDB cross-tenant isolation audit, dual-storage multilingual test, and vector reconciliation recovery test.
- **Risks & Mitigation:**
  - *Risk:* Raw PII accidentally sent to external translation LLM. *Mitigation:* Hard pipeline ordering test asserting Stage 3 (`redacting`) completes and scrubs text before Stage 4 (`translating`) executes, verified via outbound `httpx` mock spy.
- **Definition of Done & Gate:** **Gate 3** — PII recall `>= 99.5%`, ChromaDB cross-tenant leakage `0`, dual-language storage and vector reconciliation verified.

---

### Phase 4: Lyra AI Core Intelligence — Hierarchical Taxonomy, Hybrid ABSA & Custom Themes
- **Objective:** Deliver the 3-tier deterministic-first Hybrid ABSA & Multi-Label Theme Classifier, Enterprise Bespoke Taxonomy & Custom Theme Query Rules, human override telemetry, and asynchronous historical backfill re-tagging.
- **Scope:** `F-04.1`, `F-04.2`, `F-04.3`, `F-10.5` (taxonomy/prompt versioning).
  - **Tables:** `taxonomy_versions`, `categories`, `themes`, `theme_rules`, `feedback_theme_mentions`, `ai_model_prompts`.
  - **Endpoints:** All Domain 6 (`/taxonomy`, `/taxonomy/categories`, `/taxonomy/themes*`, `/feedback/{id}/theme-mentions`).
- **Prerequisites:** Gate 3 passed.
- **Ordered Tasks:**
  1. **Database/Vector:** Seed `ai_model_prompts` (`absa_classifier`, `observation_namer`) and verify Universal vs Bespoke `themes` RLS policies.
  2. **AI Pipeline:** Implement Tier A (`theme_rules` Boolean AST + semantic anchor matcher), Tier B (`BAAI/bge-m3` calibrated multi-label theme head + local DeBERTa-v3 aspect-sentiment cross-encoder), and Tier C (structured JSON ZDR LLM fallback for borderline `0.35..0.75` or contrastive clauses); record `taxonomy_version_id`, `model_identifier`, `prompt_version_id`.
  3. **Backend:** Implement Taxonomy & Custom Theme CRUD, `backfill_theme` chunked worker (strictly exempt from monthly quota billing), and human theme override endpoint updating `override_rate_30d`.
  4. **Frontend:** Build Screen 6 Taxonomy Tab (`/taxonomy`) with `Category -> Theme` tree, Custom Theme Query Rule editor with live test preview, Archive action, and Realtime Backfill progress bar.
  5. **Tests:** Run `QA-AI-01` (Theme F1 `>= 0.85`), `QA-AI-02` (ABSA Macro-F1 `>= 0.87`, contrastive `>= 0.83`), custom rule matching & non-quota backfill integration tests.
- **Risks & Mitigation:**
  - *Risk:* Theme classification drift over time when underlying LLM provider updates. *Mitigation:* Local pinned Tier B specialist models handle ~80%+ of volume deterministically; Tier C pinned to versioned model snapshots + `temperature = 0.0` + `override_rate_30d` drift alert.
- **Definition of Done & Gate:** **Gate 4** — golden benchmark passes `QA-AI-01` & `QA-AI-02`, custom themes & historical backfill verified end-to-end.

---

### Phase 5: Precision Insights Engine — Observations, Verbatim Snippets & Curation Governance
- **Objective:** Build exact character-offset verbatim Snippet extraction, online incremental Observation assignment + HDBSCAN cluster discovery, anti-drift centroid locking, bold UI highlighting, and strict Observation governance workflows (rename, theme min-1 invariant, non-reassign snippet removal, irreversible Merge).
- **Scope:** `F-04.4`, `F-04.5`, `F-04.6`.
  - **Tables:** `observations`, `observation_themes`, `observation_snippets`, `observation_merge_history`.
  - **Endpoints:** All Domain 7 (`/observations/search`, `/observations/{id}*`, `/observations/merge`).
- **Prerequisites:** Gate 4 passed.
- **Ordered Tasks:**
  1. **Database/Vector:** Verify `trg_observation_themes_min_one` trigger, unique active snippet index, and ChromaDB `org_{hex}_snippets` / `org_{hex}_observations` metadata updates on merge.
  2. **AI Pipeline:** Build exact span extractor with mandatory `normalized_text[char_start:char_end] == snippet_text` assertion, online cosine `>= 0.80` assignment with damped EMA centroid lock (`>= 50` snippets), and periodic HDBSCAN discovery worker respecting `do_not_reassign = TRUE` and `is_manually_curated = TRUE`.
  3. **Backend:** Implement Observation search/detail endpoints, rename (`edit_observations`), theme link/unlink (`422 OBSERVATION_MIN_ONE_THEME_REQUIRED`), snippet remove (`manage_observations` + `do_not_reassign = TRUE`), and atomic transactional irreversible `POST /observations/merge` (`confirmation_phrase == "MERGE"`, `observation_merge_history`, `audit_logs`, ChromaDB sync).
  4. **Frontend:** Build `HighlightedTextSpan` exact bold offset renderer, Observation Slide-Over Inspector, Screen 6 Observations Tab (`/observations`), disabled last-theme chip guard, and red Irreversible Merge Confirmation Modal.
  5. **Tests:** Run `QA-AI-03` (`100%` exact char offsets), `QA-AI-04` (`IoU >= 0.80`), `QA-AI-05` (`ARI >= 0.78`), and `QA-SEC-03` curation invariants (min-1 theme trigger, 3-cycle non-reassignment proof, irreversible merge audit & ChromaDB sync).
- **Risks & Mitigation:**
  - *Risk:* UTF-8 byte vs UTF-16 JS string offset mismatch on emojis/accented text corrupting bold UI highlights. *Mitigation:* Standardize character offsets on Unicode codepoints (Python `str` indices) and convert cleanly via `[...text]` codepoint slicing in TypeScript `HighlightedTextSpan`.
- **Definition of Done & Gate:** **Gate 5** — `100%` exact snippet highlighting verified across multilingual/emoji text, all 3 governance invariants proven under automated audit.

---

### Phase 6: CX Analytical Engine, Pre-Aggregated Rollups, Impact Analysis & Anomaly Detection
- **Objective:** Implement the sub-500ms rollup engine, all Core & Proprietary CX metrics, Single Data-Type guardrail, exact 200-point Impact Analysis engine (NPS, Net Sentiment, Average Score), PoP statistical significance testing, and real-time seasonal/EWMA/MAD Anomaly Detection.
- **Scope:** `F-05.1`, `F-05.2`, `F-05.3`, `F-05.4`, `F-05.5`.
  - **Tables:** `daily_metric_rollups`, `daily_theme_rollups`, `impact_analysis_cache`, `anomalies`.
  - **Endpoints:** All Domain 8 (`/analytics/metrics`, `/analytics/timeseries`, `/analytics/impact`, `/analytics/themes-breakdown`) & Domain 9 (`/anomalies*`).
- **Prerequisites:** Gates 4 & 5 passed.
- **Ordered Tasks:**
  1. **Database/Vector:** Implement incremental rollup upsert SQL (`refresh_daily_rollups` computing additive `nps_pos_weight_sum`, `nps_neg_weight_sum`, `score_gain_weight_sum`, `score_loss_weight_sum`), `impact_analysis_cache`, `NOTIFY org_cache_invalidate`, and `pg_cron` 10-min rollup + hourly anomaly jobs.
  2. **Backend:** Build FastAPI L1 `TTLCache` + `LISTEN` invalidator, `MetricsService` (rollup fast-path + JSONB raw fallback), `SingleDataTypeGuard` (`422 SINGLE_DATA_TYPE_REQUIRED`), `ImpactAnalysisService` (exact 200-pt & $[S_{\min}, S_{\max}]$ decomposition + PoP deltas + Welch/Z-test significance), and `AnomalyDetector` (seasonal weekday EWMA + MAD Z-score + `n >= 15` floor).
  3. **Frontend:** Build Screen 4 (`/analytics`, `/analytics/impact`) with KPI scorecards, Average Score Single Data-Type inline selector banner, interactive ECharts Diverging Impact Analysis chart with PoP markers & 200-pt footer, and Screen 7 Anomaly Center (`/anomalies`).
  4. **Tests:** Run `QA-MATH-01` through `QA-MATH-07` (worked numerical proofs + 1,000-run Hypothesis conservation fuzzing + rollup-vs-raw equivalence `< 1e-6` + anomaly precision/recall & 0% low-volume false positives).
- **Risks & Mitigation:**
  - *Risk:* Drift between incremental `daily_theme_rollups` and raw tables after Observation edits or GDPR erasures. *Mitigation:* Incremental rollup worker recomputes affected `(organization_id, bucket_date)` slices atomically from canonical `feedback_items` + `feedback_theme_mentions` using idempotent `INSERT ... ON CONFLICT DO UPDATE`.
- **Definition of Done & Gate:** **Gate 6** — 100% pass on `QA-MATH-01..07`, P95 Impact Analysis `< 450ms` verified.

---

### Phase 7: Feedback Explorer, Custom Reports, Drag-and-Drop Dashboards, Sharing & Exports
- **Objective:** Deliver the unified Boolean Query DSL & Hybrid Semantic/FTS Feedback Explorer, Instant AI Summaries, 9-chart Custom Report Builder, 12-column Drag-and-Drop Dashboards with Global Filter Overrides, zero-PII External Share Links, and async CSV/PDF exports.
- **Scope:** `F-07.1`, `F-07.2`, `F-07.3`, `F-07.4`, `F-08.1`, `F-08.2`, `F-08.3`, `F-08.4`.
  - **Tables:** `reports`, `dashboards`, `dashboard_widgets`, `share_links`, `export_jobs`.
  - **Endpoints:** Domain 5 (`/feedback/search`, `/feedback/{id}`, `/feedback/summarize`, `/attributes`) & Domain 12 (`/reports*`, `/dashboards*`, `/share-links*`, `/public/shared/{token}`, `/exports*`).
- **Prerequisites:** Gates 5 & 6 passed.
- **Ordered Tasks:**
  1. **Database/Vector:** Verify `search_tsv` GIN + `pg_trgm` indexes and `exports/` Supabase Storage RLS.
  2. **Backend:** Implement recursive-descent Boolean Query DSL AST parser -> parameterized PostgreSQL `tsquery`; Hybrid Search RRF merger (ChromaDB dense + PG FTS + PG RLS intersection); SSE Instant AI Summary endpoint; Reports/Dashboards CRUD (enforcing Free caps: 3 reports, 1 dashboard, 6 widgets); External Share Link token/passcode/expiry service (strictly PII-stripped); async `generate_export_csv` (streaming gzip) & `generate_export_pdf` (WeasyPrint vector charts) workers.
  3. **Frontend:** Build Screen 3 (`/feedback` with `UnifiedFilterBar`, Boolean DSL editor, Semantic toggle, virtualized feed, Instant Summary SSE drawer), Screen 5 (`/reports`, `/reports/new`, `/dashboards/:id` with `react-grid-layout`, global filter override bar, Share modal, Export toast), and `/shared/:token` Public Read-Only View.
  4. **Tests:** Boolean DSL AST fuzzing (SQL injection impossibility check), Hybrid search `< 300ms` latency test, External Share zero-PII audit (`QA-SEC-03`), async CSV/PDF export Realtime E2E, Playwright Dashboard drag-and-drop E2E.
- **Risks & Mitigation:**
  - *Risk:* WeasyPrint PDF rendering blocking async FastAPI event loop. *Mitigation:* PDF jobs execute exclusively inside `analytics-agent-workers` using a bounded Python `ProcessPoolExecutor` and upload outputs to Supabase Storage.
- **Definition of Done & Gate:** **Gate 7** — Explorer, Reports, Dashboards, External Share Links, and CSV/PDF Exports pass all integration, security, and Playwright E2E checks.

---

### Phase 8: Agentic CX Layer — Proactive Insights ("Stories") & Lyra Agent Copilot
- **Objective:** Deliver autonomous weekly/quarterly Proactive Insights (all 4 Story types with MMR quote diversity) on the Homepage and the streaming, grounded Lyra Agent conversational CX copilot with interactive shareable Artifacts, strict anti-hallucination verifier, and Slack/Teams bots.
- **Scope:** `F-06.2`, `F-06.3`.
  - **Tables:** `proactive_stories`, `story_observations`, `lyra_conversations`, `lyra_messages`, `lyra_artifacts`.
  - **Endpoints:** Domain 10 (`/stories*`) & Domain 11 (`/lyra/conversations*`, `/lyra/artifacts/{id}`, `/bots/slack/events`, `/bots/teams/messages`).
- **Prerequisites:** Gates 5 & 6 passed.
- **Ordered Tasks:**
  1. **Database/Vector:** Seed `ai_model_prompts` (`story_top_issues`, `story_top_praises`, `story_growing_issues`, `story_feature_requests`, `lyra_agent_planner`, `lyra_agent_synthesizer`) and enable Supabase Realtime on `proactive_stories`.
  2. **AI Pipeline:** Implement `ProactiveStoriesAgent` (all 4 deterministic ranking formulas + MMR quote diversity selector + 4-section JSON assembly) scheduled via `pg_cron`; implement `LyraAgentOrchestrator` (7 structured internal tools + deterministic Metric & Quote Citation Verifier Gate with 2-retry repair + Pydantic `ArtifactSpec` builder + action confirmation pause).
  3. **Backend:** Implement Stories API, Lyra Conversations & SSE streaming endpoint (`tool_start`, `tool_result`, `token`, `artifact`, `citations`, `action_confirmation_required`, `follow_ups`, `done`), Artifact retrieval, and Slack/Teams bot webhook handlers.
  4. **Frontend:** Build Screen 1 Proactive Insights Homepage (`/insights` with Space selector, 4 Story cards, 4-section drill-down drawer, "Ask Lyra" handoff) and Screen 2 Lyra Agent Workspace (`/lyra` split-pane chat + live ECharts/Table Artifact canvas + clickable `[Q1]` quote chips + Action Confirmation card).
  5. **Tests:** Run `QA-AI-08` (`100%` verifiable quote citations), `QA-AI-09` (`100%` grounded metrics), `QA-AI-10` (`0%` prompt injection hijack), end-to-end weekly/quarterly Story generation & MMR diversity test, Playwright Lyra SSE + Artifact E2E.
- **Risks & Mitigation:**
  - *Risk:* LLM fabricating persuasive-sounding NPS numbers or paraphrasing customer quotes. *Mitigation:* Mandatory deterministic Verifier Gate cross-checking every emitted number against tool JSON and every `[Qn]` quote against `observation_snippets` before client delivery.
- **Definition of Done & Gate:** **Gate 8** — 100% pass on `QA-AI-08..10`, 4 Story types published and verified per Space, Lyra SSE + Artifacts + Slack/Teams bots verified.

---

### Phase 9: MCP Server, Workflows/Automations & Full 70-Connector Catalog Expansion
- **Objective:** Mount the standards-compliant MCP Server (`/mcp/v1`), build scheduled digests, anomaly/threshold alerting workflows, Jira/Linear/Outbound Webhook integrations, and expand the native connector suite from the 10 flagship connectors to all 70 cataloged channels.
- **Scope:** `F-06.4`, `F-09.1`, `F-09.2`, `F-09.3`, and remaining 60 connectors across `F-02.1`, `F-02.2`, `F-02.3`, `F-02.4`, `F-02.5`, `F-02.6`.
  - **Tables:** `mcp_audit_logs`, `workflows`, `workflow_runs`, `alert_subscriptions`.
  - **Endpoints:** All 7 MCP tools at `/mcp/v1` (`list_spaces`, `get_metrics`, `run_impact_analysis`, `search_observations`, `get_verbatim_quotes`, `summarize_theme`, `create_external_ticket`) + Domain 13 (`/workflows*`, `/integrations/tickets`, `/alert-subscriptions`).
- **Prerequisites:** Gates 7 & 8 passed.
- **Ordered Tasks:**
  1. **Database/Vector:** Verify `mcp_audit_logs` immutability RLS and `pg_cron` `dispatch_scheduled_workflows`.
  2. **Backend (MCP):** Mount Python `mcp` SDK ASGI app at `/mcp/v1` (Streamable HTTP + SSE), enforce OAuth2/`cm_mcp_*` scoping (`mcp_read` / `mcp_act`), Space ACL injection, `SET TRANSACTION READ ONLY` for read tools, `20/hr` mutation cap on `create_external_ticket`, and `mcp_audit_logs` capture.
  3. **Backend (Workflows & 70 Connectors):** Build workflow rule evaluator (cron digests, anomaly/threshold triggers, cooldown deduplication), dispatchers (Email HTML+PDF, Slack Block Kit, Teams Adaptive Cards, Jira REST v3, Linear GraphQL, HMAC-signed Outbound Webhooks with retry); implement remaining 60 connectors on `BaseConnector` using shared OAuth2/Cursor/Pagination mixins grouped by category (Surveys 3, Support 13, Reviews 16, Social 9, Voice 9, CRM/Analytics 10).
  4. **Frontend:** Build Screen 7 Workflows Studio (`/workflows` rule builder, Live Test, run logs), Jira/Linear ticket creation modal on Observations/Anomalies, and MCP Audit Logs viewer (`/admin/governance`).
  5. **Tests:** MCP protocol compliance + `mcp_read`/`mcp_act` scope audit (`QA-SEC-03`), workflow cooldown & Jira/Linear/Webhook mock contract tests, parameterized contract test suite validating all 70 connector schemas & cursor checkpoints.
- **Risks & Mitigation:**
  - *Risk:* Maintaining 70 bespoke connector implementations without regressions. *Mitigation:* Declarative provider profiles (REST pagination strategy, auth scheme, field mapping) built on 4 reusable Python connector base mixins (`CursorRestConnector`, `PageRestConnector`, `WebhookStreamConnector`, `AudioCallConnector`) with VCR/recorded HTTP contract fixtures.
- **Definition of Done & Gate:** **Gate 9** — MCP client interoperability verified (Claude/HTTP test client), workflows & cooldowns proven, all 70 connectors pass schema/auth/cursor contract tests.

---

### Phase 10: Enterprise Hardening, GDPR Cascade Audit, AI Governance, Load SLOs & Launch
- **Objective:** Finalize GDPR/CCPA multi-store erasure cascade + compliance certificates, AI Governance dashboard (ISO 42001 / EU AI Act), ChromaDB backup/DR restore drill, 5M-row scale certification via `locust`, and full cross-persona launch sign-off.
- **Scope:** `F-10.3`, `F-10.5`, plus full cross-cutting non-functional certification (`QA-SEC-01..05`, `QA-MATH-01..07`, `QA-AI-01..10`, Scale SLOs).
  - **Tables:** `gdpr_deletion_requests`, `ai_model_prompts`, all 54 tables under production load.
  - **Endpoints:** Domain 14 (`/gdpr/erasure-requests*`, `/governance/ai-overview`, `/governance/mcp-logs`).
- **Prerequisites:** Gate 9 passed.
- **Ordered Tasks:**
  1. **Backend:** Implement `execute_gdpr_erasure` multi-store cascade worker (ChromaDB verify-zero -> Supabase Storage delete -> PostgreSQL cascade -> Observation & Rollup recompute -> SHA-256 Compliance Certificate); implement `snapshot_chromadb` backup & restore CLI; implement `/governance/ai-overview`.
  2. **Frontend:** Build GDPR Erasure Console (`/admin/gdpr` with certificate download) and AI Governance Dashboard (`/admin/governance`), polish accessibility (WCAG 2.1 AA axe-core audit) and responsive breakpoints.
  3. **Verification & Load:** Execute full `QA-SEC-04` GDPR zero-footprint audit; run 5M-row `locust` benchmark certifying all P50/P95/P99 SLOs (`Dashboard < 400ms`, `Impact < 450ms`, `Search < 300ms`, `ChromaDB < 80ms`, `NLP >= 500 items/min`); execute ChromaDB volume wipe + full snapshot/PostgreSQL rebuild DR drill; run full Playwright Free & Enterprise regression suite.
- **Risks & Mitigation:**
  - *Risk:* Rollup recomputation latency spikes during bulk GDPR deletion. *Mitigation:* Batch affected `(organization_id, bucket_date)` pairs into low-priority `refresh_daily_rollups` chunks while immediately purging `feedback_items` and ChromaDB vectors so erased subject data becomes invisible instantaneously.
- **Definition of Done & Gate:** **Gate 10 (Launch Sign-Off)** — 100% pass across all Security, Mathematical, AI Benchmark, GDPR Cascade, DR Drill, and Scale SLO audits.
