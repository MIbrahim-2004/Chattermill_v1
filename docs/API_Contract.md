# FastAPI REST, SSE Streaming & MCP API Contract (`API_Contract.md`)

> **Document Scope:** Complete, developer-ready API specification for the FastAPI backend (`/api/v1/*`) and mounted Model Context Protocol server (`/mcp/v1`). Defines global HTTP conventions, the Unified Filter & Boolean Query DSL, every endpoint across all 14 functional domains with exact Pydantic v2 request/response schemas, RBAC permissions, plan entitlements, status codes, and MCP tool JSON schemas.
>
> **Cross-References:** [features.md](./features.md) | [Architecture.md](./Architecture.md) | [Database_Schema.md](./Database_Schema.md) | [AI_ML_Pipeline.md](./AI_ML_Pipeline.md) | [UI_UX_Specs.md](./UI_UX_Specs.md)

---

## 1. Global API Conventions

### 1.1 Base URLs & Versioning
- **REST & SSE API:** `/api/v1` (JSON `Content-Type: application/json`; SSE endpoints return `text/event-stream`).
- **MCP Server:** `/mcp/v1` (Streamable HTTP `POST /mcp/v1`, legacy SSE `GET /mcp/v1/sse` + `POST /mcp/v1/messages`).
- **Health Probes (Unauthenticated):** `GET /health/live` (200 OK), `GET /health/ready` (verifies PostgreSQL + ChromaDB connectivity, 200 or 503).

### 1.2 Authentication Headers
| Auth Context | Header Format | Resolution & Guard |
| :--- | :--- | :--- |
| **Web SPA User** | `Authorization: Bearer <supabase_access_jwt>` + `X-Organization-Id: <org_uuid>` | Verified via Supabase JWKS; enforces `aal2` if `organizations.require_mfa = true`; loads `organization_members` role & permissions. |
| **REST Ingestion API** | `Authorization: Bearer cm_live_<token>` OR `X-Project-Key: cm_live_<token>` | SHA-256 lookup in `api_keys` where `key_type = 'ingestion'` and `revoked_at IS NULL`. |
| **MCP Client** | `Authorization: Bearer <oauth2_jwt_or_cm_mcp_token>` | Validates `mcp_read` / `mcp_act` scope & Space ACLs; Enterprise plan required. |
| **External Share Link** | `X-Share-Token: <64_hex_token>` (+ optional `X-Share-Passcode: <plain>`) | SHA-256 lookup in `share_links`; strictly read-only, zero PII, zero mutation access. |
| **Inbound Provider Webhook** | Provider-specific HMAC header (e.g., `X-Hub-Signature-256`) | Verified via decrypted `webhook_secret_vault_id`; timestamp skew <= 300s. |

### 1.3 Standard Headers & Pagination
- **Idempotency:** Write endpoints (`POST /ingest/*`, `POST /observations/merge`, `POST /workflows/*/test`, `POST /gdpr/erasure-requests`) accept `Idempotency-Key: <uuid>`.
- **Rate-Limit & Quota Response Headers:**
  - `X-Request-Id: <uuid>`
  - `X-RateLimit-Limit: 600`
  - `X-RateLimit-Remaining: 594`
  - `X-RateLimit-Reset: 1767225660`
  - `X-Quota-Used: 842` / `X-Quota-Limit: 1000` (on ingestion/org endpoints)
  - `X-Lookback-Clamped: 90d` (emitted whenever Free tier lookback window clamps a query)
- **Keyset Cursor Pagination Envelope (`PaginatedResponse[T]`):**
  ```json
  {
    "items": [],
    "next_cursor": "eyJjcmVhdGVkX2F0IjoiMjAyNi0xMi0xNVQxMDowMDowMFoiLCJpZCI6IjM4ZmEuLi4ifQ==",
    "has_more": true,
    "total_estimate": 14280
  }
  ```

### 1.4 Standard Error Envelope (`ErrorResponse`)
```json
{
  "error_code": "SINGLE_DATA_TYPE_REQUIRED",
  "message": "Average Score requires filtering to a single data_type with a uniform rating scale.",
  "details": {
    "detected_data_types": ["nps", "app_review"]
  },
  "request_id": "9f8c2a1b-4d6e-41f3-b91e-1c7a4c2f9a10"
}
```
**Canonical Error Codes:** `UNAUTHORIZED` (401), `MFA_REQUIRED` (403), `PERMISSION_DENIED` (403), `PLAN_UPGRADE_REQUIRED` (403), `SEAT_LIMIT_REACHED` (403), `SOURCE_LIMIT_REACHED` (403), `MONTHLY_QUOTA_EXCEEDED` (402), `NOT_FOUND` (404), `CONFLICT` (409), `VALIDATION_ERROR` (422), `SINGLE_DATA_TYPE_REQUIRED` (422), `OBSERVATION_MIN_ONE_THEME_REQUIRED` (422), `MERGE_CONFIRMATION_REQUIRED` (422), `RATE_LIMIT_EXCEEDED` (429), `INTERNAL_ERROR` (500).

---

## 2. Unified Filter & Boolean Query DSL (`FilterDSL`)

Shared identically across Feedback Explorer, Analytics, Impact Analysis, Reports, Dashboards, Spaces, Exports, and Lyra Agent:

```python
class AttributePredicate(BaseModel):
    key: str = Field(min_length=1, max_length=128)
    op: Literal["eq", "neq", "in", "not_in", "gt", "gte", "lt", "lte", "contains", "exists"]
    value: str | int | float | bool | list[str | int | float] | None = None

class FilterDSL(BaseModel):
    date_from: datetime | None = None                    # ISO-8601 UTC
    date_to: datetime | None = None                      # ISO-8601 UTC
    date_preset: Literal["7d", "30d", "90d", "qtd", "ytd", "12m", "all"] | None = None
    space_id: UUID | None = None                         # Intersects with Space's saved space_rules
    channels: list[str] | None = None                    # channel_category_enum values
    data_source_ids: list[UUID] | None = None
    data_types: list[str] | None = None                  # data_type_enum values
    category_ids: list[UUID] | None = None
    theme_ids: list[UUID] | None = None
    observation_ids: list[UUID] | None = None
    sentiments: list[Literal["positive", "neutral", "negative"]] | None = None
    score_min: float | None = None
    score_max: float | None = None
    languages: list[str] | None = None                   # ISO codes
    has_text: bool | None = None
    include_duplicates: bool = False
    attributes: list[AttributePredicate] = Field(default_factory=list)
    boolean_query: str | None = Field(default=None, max_length=1000)
    search_mode: Literal["keyword", "semantic", "hybrid"] = "keyword"
```

### Boolean Query DSL Grammar (`boolean_query`)
- **Tokens:** Quoted phrases (`"apple pay"`), bare terms (`timeout`), prefix wildcard (`crash*`), boolean operators (`AND`, `OR`, `NOT` — case-insensitive), parentheses `(` `)`.
- **Compiler Guarantee:** Parsed in Python via recursive-descent AST parser (NEVER raw string concatenation into SQL) and compiled into parameterized PostgreSQL `websearch_to_tsquery` / `tsquery` expressions. Invalid syntax returns `422 VALIDATION_ERROR` with exact character position.

---

## 3. Exhaustive REST & SSE Endpoint Catalog

### Domain 1: Auth, SSO, MFA & RBAC

| Method | Path | Permission / Entitlement | Request Schema | Response Schema | Status Codes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `GET` | `/api/v1/auth/me` | Authenticated JWT | — | `CurrentUserProfile { user, memberships[], active_org, role, permissions[], plan_tier, entitlements, allowed_space_ids }` | `200`, `401` |
| `POST` | `/api/v1/orgs/{org_id}/members/invite` | `manage_users` (Seat cap check on Free) | `InviteMemberRequest { email, role_id, restricted_to_assigned_spaces, space_ids[], allowed_source_ids[] }` | `OrganizationMemberResponse` | `201`, `403 (SEAT_LIMIT_REACHED)`, `409` |
| `GET` | `/api/v1/orgs/{org_id}/members` | `manage_users` | Query: `cursor`, `limit`, `status` | `PaginatedResponse[OrganizationMemberResponse]` | `200`, `403` |
| `PATCH` | `/api/v1/orgs/{org_id}/members/{member_id}` | `manage_users` | `UpdateMemberRequest { role_id?, restricted_to_assigned_spaces?, space_ids?, allowed_source_ids?, status? }` | `OrganizationMemberResponse` | `200`, `403`, `404` |
| `DELETE` | `/api/v1/orgs/{org_id}/members/{member_id}` | `manage_users` | — | `204 No Content` | `204`, `403`, `409 (LAST_OWNER)` |
| `GET` | `/api/v1/orgs/{org_id}/roles` | `manage_users` or `manage_roles` | — | `list[RoleWithPermissionsResponse]` | `200`, `403` |
| `POST` | `/api/v1/orgs/{org_id}/roles` | `manage_roles` + `enterprise` | `CreateRoleRequest { name, slug, description?, permission_slugs[] }` | `RoleWithPermissionsResponse` | `201`, `403`, `409` |
| `PATCH` | `/api/v1/orgs/{org_id}/roles/{role_id}` | `manage_roles` + `enterprise` | `UpdateRoleRequest { name?, description?, permission_slugs? }` | `RoleWithPermissionsResponse` | `200`, `403 (SYSTEM_ROLE_IMMUTABLE)`, `404` |
| `DELETE` | `/api/v1/orgs/{org_id}/roles/{role_id}` | `manage_roles` + `enterprise` | — | `204 No Content` | `204`, `409 (ROLE_IN_USE)` |
| `PUT` | `/api/v1/orgs/{org_id}/security/sso` | `manage_users` + `entitlement:sso` | `ConfigureSSORequest { protocol: "saml"|"oidc", metadata_xml_or_url, verified_domains[], default_role_id, require_mfa }` | `SecuritySettingsResponse` | `200`, `403`, `422` |
| `GET` | `/api/v1/orgs/{org_id}/api-keys` | `manage_api_keys` | — | `list[ApiKeyMetadataResponse]` (never returns secret) | `200`, `403` |
| `POST` | `/api/v1/orgs/{org_id}/api-keys` | `manage_api_keys` + `enterprise` | `CreateApiKeyRequest { name, key_type: "ingestion"|"mcp"|"admin_api", scopes[], allowed_space_ids?, expires_at? }` | `CreateApiKeyResponse { id, key_prefix, plaintext_secret_once, scopes, created_at }` | `201`, `403`, `422` |
| `DELETE` | `/api/v1/orgs/{org_id}/api-keys/{key_id}` | `manage_api_keys` | — | `204 No Content` (sets `revoked_at`) | `204`, `404` |

### Domain 2: Organizations, Billing, Subscriptions & Quotas

| Method | Path | Permission / Entitlement | Request Schema | Response Schema | Status Codes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `POST` | `/api/v1/orgs` | Authenticated JWT | `CreateOrgRequest { name, slug, default_timezone }` | `OrganizationResponse` (provisions Free subscription, default Space, Universal taxonomy link) | `201`, `409` |
| `GET` | `/api/v1/orgs/{org_id}/settings` | Authenticated member | — | `OrganizationSettingsResponse` | `200`, `403` |
| `PATCH` | `/api/v1/orgs/{org_id}/settings` | `manage_users` | `UpdateOrgSettingsRequest { name?, default_timezone?, pii_mode?, pii_allowlist?, require_mfa? }` | `OrganizationSettingsResponse` | `200`, `403 (PLAN_UPGRADE_REQUIRED for reversible_vault)` |
| `GET` | `/api/v1/orgs/{org_id}/billing/usage` | `manage_billing` or `manage_integrations` | Query: `months` (default 6) | `UsageQuotaOverviewResponse { subscription, current_period: UsageQuotaItem, history[], active_sources_count, active_users_count }` | `200`, `403` |
| `POST` | `/api/v1/orgs/{org_id}/billing/upgrade-request` | `manage_billing` | `UpgradeRequest { target_monthly_volume, contact_email, notes? }` | `UpgradeRequestAckResponse` | `202`, `403` |

### Domain 3: Spaces & Space Rules

| Method | Path | Permission / Entitlement | Request Schema | Response Schema | Status Codes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `GET` | `/api/v1/spaces` | `view_feedback` | — | `list[SpaceResponse]` (filtered by `space_members` if restricted) | `200` |
| `POST` | `/api/v1/spaces` | `manage_spaces` + `entitlement:spaces` | `CreateSpaceRequest { name, description?, filter_dsl: FilterDSL, proactive_insights_enabled, member_user_ids[] }` | `SpaceDetailResponse` | `201`, `403`, `409` |
| `GET` | `/api/v1/spaces/{space_id}` | `view_feedback` (Space ACL) | — | `SpaceDetailResponse { space, filter_dsl, members[], preview_volume_30d }` | `200`, `403`, `404` |
| `PATCH` | `/api/v1/spaces/{space_id}` | `manage_spaces` + `entitlement:spaces` | `UpdateSpaceRequest { name?, description?, filter_dsl?, proactive_insights_enabled?, member_user_ids? }` | `SpaceDetailResponse` | `200`, `403`, `404` |
| `DELETE` | `/api/v1/spaces/{space_id}` | `manage_spaces` | — | `204 No Content` (cannot archive `is_default = true`) | `204`, `409` |

### Domain 4: Data Sources, Connectors, CSV Uploader, REST Ingestion API & Webhooks

| Method | Path | Permission / Entitlement | Request Schema | Response Schema | Status Codes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `GET` | `/api/v1/connectors/catalog` | Authenticated member | Query: `category?`, `search?` | `list[ConnectorCatalogItem]` (all 70 connectors with `tier_required`, `auth_mode`, `supported_data_types`) | `200` |
| `GET` | `/api/v1/data-sources` | `view_feedback` | — | `list[DataSourceWithHealthResponse]` | `200` |
| `POST` | `/api/v1/data-sources/integrations` | `manage_integrations` (Free source limit=1 + tier connector check) | `CreateIntegrationRequest { name, slug, connector_key, default_data_type, credentials{}, config{}, poll_interval_minutes }` | `DataSourceWithHealthResponse` (stores creds in Supabase Vault, tests health) | `201`, `403 (SOURCE_LIMIT_REACHED / PLAN_UPGRADE_REQUIRED)`, `422` |
| `PATCH` | `/api/v1/data-sources/{source_id}/integration` | `manage_integrations` | `UpdateIntegrationRequest { name?, credentials?, config?, poll_interval_minutes?, is_active? }` | `DataSourceWithHealthResponse` | `200`, `403`, `404` |
| `DELETE` | `/api/v1/data-sources/{source_id}` | `manage_integrations` | Query: `purge_data: bool = false` | `204 No Content` | `204`, `403` |
| `POST` | `/api/v1/data-sources/{source_id}/sync` | `manage_integrations` | — | `SyncRunQueuedResponse { sync_run_id, job_id, status: "queued" }` | `202`, `402 (MONTHLY_QUOTA_EXCEEDED)`, `409` |
| `GET` | `/api/v1/data-sources/{source_id}/sync-runs` | `manage_integrations` | Query: `cursor`, `limit` | `PaginatedResponse[ConnectorSyncRunResponse]` | `200` |
| `POST` | `/api/v1/uploads/csv/presign` | `manage_integrations` | `PresignUploadRequest { filename, content_type, byte_size }` (Free max 10MB; Ent max 250MB) | `PresignUploadResponse { upload_id, signed_upload_url, storage_path, expires_in_seconds }` | `200`, `413`, `403` |
| `POST` | `/api/v1/uploads/csv/{upload_id}/preview` | `manage_integrations` | `CsvMappingPreviewRequest { delimiter?, encoding?, mapping: CsvColumnMapping }` | `CsvValidationPreviewResponse { total_rows, valid_rows, warning_rows, invalid_rows, sample_parsed[], quota_remaining, will_exceed_quota, sample_errors[] }` | `200`, `422` |
| `POST` | `/api/v1/uploads/csv/{upload_id}/commit` | `manage_integrations` | `CsvCommitRequest { data_source_id?, new_source_name?, default_data_type, mapping: CsvColumnMapping, skip_invalid_rows: bool }` | `SyncRunQueuedResponse { sync_run_id, job_id }` | `202`, `402 (MONTHLY_QUOTA_EXCEEDED)`, `403 (SOURCE_LIMIT_REACHED)` |
| `POST` | `/api/v1/uploads/audio/presign` | `manage_integrations` + `enterprise` | `PresignUploadRequest` (MP3/WAV/M4A/OGG <= 100MB) | `PresignUploadResponse` | `200`, `403`, `415` |
| `POST` | `/api/v1/ingest/feedback` | API Key (`ingest:write`) + `entitlement:ingestion_api` | `IngestFeedbackItem { data_source_slug, data_type, external_id?, created_at, text?, score?, score_scale_min?, score_scale_max?, author_id?, author_email?, language_hint?, attributes{}, upsert?: bool }` | `IngestSingleResponse { feedback_id, status: "queued"|"duplicate_ignored"|"updated", quota_remaining }` | `202`, `200`, `402`, `422` |
| `POST` | `/api/v1/ingest/feedback/batch` | API Key (`ingest:write`) + `entitlement:ingestion_api` | `IngestBatchRequest { items: list[IngestFeedbackItem] (max 500) }` | `IngestBatchResponse { accepted_count, duplicate_count, rejected_items[], quota_remaining }` | `202`, `402`, `422` |
| `POST` | `/api/v1/webhooks/inbound/{integration_id}` | Provider HMAC signature | Raw JSON payload | `WebhookAckResponse { event_id, status: "accepted" }` | `202`, `401 (INVALID_SIGNATURE)`, `404` |

### Domain 5: Feedback Explorer, Hybrid Search, PII Reveal & Instant AI Summary

| Method | Path | Permission / Entitlement | Request Schema | Response Schema | Status Codes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `POST` | `/api/v1/feedback/search` | `view_feedback` (`semantic`/`hybrid` requires `entitlement:semantic_search`) | `FeedbackSearchRequest { filter: FilterDSL, sort_by: "created_at"|"score"|"relevance", sort_dir: "asc"|"desc", cursor?, limit: int = 25 (max 100) }` | `PaginatedResponse[FeedbackCardResponse]` (includes `original_text`, `translated_text`, `detected_language`, `score`, `attributes`, `theme_mentions[]`, `highlighted_snippets[]` with exact `char_start`/`char_end`) | `200`, `403`, `422` |
| `GET` | `/api/v1/feedback/{feedback_id}` | `view_feedback` | — | `FeedbackDetailResponse` (full metadata, translation info, all mentions, all snippets, `pii_redactions_count`, `can_reveal_pii`) | `200`, `404` |
| `POST` | `/api/v1/feedback/{feedback_id}/reveal-pii` | `view_pii` + `entitlement:reversible_pii` | `RevealPiiRequest { reason: str (min 5 chars) }` | `RevealPiiResponse { feedback_id, unredacted_text, entities[] }` (writes immutable `audit_logs` record) | `200`, `403`, `404` |
| `POST` | `/api/v1/feedback/summarize` | `view_feedback` + `use_lyra_agent` + `enterprise` | `InstantSummaryRequest { filter: FilterDSL }` | **SSE Stream (`text/event-stream`):** events `status`, `token`, `citations`, `done` (`{ summary_bullets[], top_issues[], top_praises[], verified_quotes[], sample_size }`) | `200 (SSE)`, `403`, `422` |
| `GET` | `/api/v1/attributes` | `view_feedback` | — | `list[AttributeDefinitionResponse]` (org schema registry for Filter Bar autocomplete) | `200` |

### Domain 6: Taxonomy, Categories, Themes & Historical Backfill

| Method | Path | Permission / Entitlement | Request Schema | Response Schema | Status Codes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `GET` | `/api/v1/taxonomy` | `view_feedback` | Query: `include_archived: bool = false`, `version_id?` | `TaxonomyTreeResponse { active_version, categories: [{ id, name, themes: [{ id, name, description, is_custom, rules[], mention_count_30d }] }] }` | `200` |
| `POST` | `/api/v1/taxonomy/categories` | `manage_themes` + `entitlement:custom_themes` | `CreateCategoryRequest { name, description?, display_order? }` | `CategoryResponse` | `201`, `403`, `409` |
| `POST` | `/api/v1/taxonomy/themes` | `manage_themes` + `entitlement:custom_themes` | `CreateThemeRequest { category_id, name, description, is_feature_request_theme?, rules: list[ThemeRuleInput], trigger_backfill: bool, backfill_date_from? }` | `ThemeWithBackfillResponse { theme, backfill_job_id? }` | `201`, `403`, `409`, `422` |
| `PATCH` | `/api/v1/taxonomy/themes/{theme_id}` | `manage_themes` + `entitlement:custom_themes` | `UpdateThemeRequest { category_id?, name?, description?, rules?, trigger_backfill?: bool, backfill_date_from? }` | `ThemeWithBackfillResponse` | `200`, `403`, `404` |
| `DELETE` | `/api/v1/taxonomy/themes/{theme_id}` | `manage_themes` + `entitlement:custom_themes` | — | `204 No Content` (archives theme via `archived_at`) | `204`, `403` |
| `POST` | `/api/v1/taxonomy/themes/{theme_id}/backfill` | `manage_themes` + `entitlement:custom_themes` | `TriggerBackfillRequest { date_from, date_to? }` | `BackfillJobResponse { job_id, estimated_items, status }` | `202`, `403` |
| `POST` | `/api/v1/feedback/{feedback_id}/theme-mentions` | `manage_themes` | `HumanThemeOverrideRequest { theme_id, sentiment: "positive"|"neutral"|"negative", action: "add"|"update"|"remove" }` | `FeedbackDetailResponse` (records `assignment_source='human_override'` for drift telemetry) | `200`, `403` |

### Domain 7: Observations, Snippets, Curation & Irreversible Merge

| Method | Path | Permission / Entitlement | Request Schema | Response Schema | Status Codes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `POST` | `/api/v1/observations/search` | `view_feedback` (Free clamped to 90d) | `ObservationSearchRequest { filter: FilterDSL, observation_type?: "issue"|"praise", status?: "active"|"archived", sort_by: "volume"|"trend_wow"|"last_seen", cursor?, limit? }` | `PaginatedResponse[ObservationSummaryResponse]` | `200` |
| `GET` | `/api/v1/observations/{observation_id}` | `view_feedback` | Query: `snippets_limit: int = 20`, `snippets_cursor?` | `ObservationDetailResponse { observation, linked_themes[], trend_series[], snippets: PaginatedResponse[SnippetWithParentResponse], merged_into_observation_id? }` | `200`, `404` |
| `PATCH` | `/api/v1/observations/{observation_id}` | `edit_observations` + `enterprise` | `UpdateObservationRequest { title?, summary? }` | `ObservationSummaryResponse` (sets `is_manually_curated = true`, audits) | `200`, `403`, `404` |
| `POST` | `/api/v1/observations/{observation_id}/themes` | `edit_observations` + `enterprise` | `LinkThemeRequest { theme_id, is_primary?: bool }` | `ObservationDetailResponse` | `200`, `403`, `409` |
| `DELETE` | `/api/v1/observations/{observation_id}/themes/{theme_id}` | `edit_observations` + `enterprise` | — | `ObservationDetailResponse` | `200`, `403`, `422 (OBSERVATION_MIN_ONE_THEME_REQUIRED)` |
| `DELETE` | `/api/v1/observations/{observation_id}/snippets/{snippet_id}` | `manage_observations` + `enterprise` | `RemoveSnippetRequest { reason? }` | `SnippetRemovedResponse { snippet_id, do_not_reassign: true, updated_snippet_count }` | `200`, `403`, `404` |
| `POST` | `/api/v1/observations/merge` | `manage_observations` + `enterprise` | `MergeObservationsRequest { target_observation_id, source_observation_ids: list[UUID] (min 1), confirm_irreversible: Literal[True], confirmation_phrase: Literal["MERGE"] }` | `MergeObservationsResponse { merge_history_id, target_observation, archived_source_ids[], snippets_moved_count }` | `200`, `403`, `422 (MERGE_CONFIRMATION_REQUIRED)` |

### Domain 8: CX Analytics, Core/Proprietary Metrics & Impact Analysis

| Method | Path | Permission / Entitlement | Request Schema | Response Schema | Status Codes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `POST` | `/api/v1/analytics/metrics` | `view_analytics` | `MetricsQueryRequest { filter: FilterDSL, metrics: list[Literal["nps","csat","ces","average_score","response_volume","net_sentiment","sentiment_distribution","positivity_index","negativity_index"]], compare_mode?: "none"|"previous_period"|"wow"|"mom"|"qoq"|"yoy"|"custom", compare_date_from?, compare_date_to? }` | `MetricsQueryResponse { metrics: dict[str, MetricResultWithDelta], sample_size, compare_sample_size?, applied_lookback_clamp? }` | `200`, `422 (SINGLE_DATA_TYPE_REQUIRED)` |
| `POST` | `/api/v1/analytics/timeseries` | `view_analytics` | `TimeseriesQueryRequest { filter: FilterDSL, metric, granularity: "hour"|"day"|"week"|"month"|"quarter", group_by?: "none"|"theme"|"category"|"data_source"|"sentiment"|"attribute:<key>", compare_mode? }` | `TimeseriesQueryResponse { series: list[{ label, points: [{ bucket, value, sample_size }] }] }` | `200`, `422 (SINGLE_DATA_TYPE_REQUIRED)` |
| `POST` | `/api/v1/analytics/impact` | `view_analytics` + `entitlement:impact_analysis` | `ImpactAnalysisRequest { filter: FilterDSL, target_metric: Literal["nps","net_sentiment","average_score"], compare_mode?: "none"|"previous_period"|"wow"|"mom"|"qoq"|"yoy"|"custom", compare_date_from?, compare_date_to?, sort_by: "total_magnitude"|"negative_impact"|"positive_impact"|"pop_drop", min_mentions: int = 5 }` | `ImpactAnalysisResponse { target_metric, overall_score, previous_score?, score_scale_range: float (200.0 for NPS/NetSentiment), conservation_check_sum: float, themes: list[{ theme_id, theme_name, category_name, positive_mentions, negative_mentions, positive_impact, negative_impact, prev_positive_impact?, prev_negative_impact?, positive_impact_delta?, negative_impact_delta? }], residuals: { neutral_or_passive_pos, neutral_or_passive_neg, unthemed_pos, unthemed_neg } }` | `200`, `403 (PLAN_UPGRADE_REQUIRED)`, `422 (SINGLE_DATA_TYPE_REQUIRED)` |
| `POST` | `/api/v1/analytics/themes-breakdown` | `view_analytics` | `ThemeBreakdownRequest { filter: FilterDSL, compare_mode?, sort_by?, limit? }` | `ThemeBreakdownResponse { rows: list[{ theme_id, theme_name, category_name, total_mentions, pct_of_feedback, net_sentiment, positivity_index, negativity_index, sentiment_distribution, volume_delta_pct? }] }` | `200` |

### Domain 9: Real-Time Statistical Anomalies

| Method | Path | Permission / Entitlement | Request Schema | Response Schema | Status Codes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `GET` | `/api/v1/anomalies` | `view_analytics` + `entitlement:anomalies` | Query: `space_id?`, `severity?`, `status?`, `date_from?`, `cursor?`, `limit?` | `PaginatedResponse[AnomalyResponse]` | `200`, `403` |
| `GET` | `/api/v1/anomalies/{anomaly_id}` | `view_analytics` + `entitlement:anomalies` | — | `AnomalyDetailResponse { anomaly, baseline_series[], top_contributing_observations[], sample_snippets[] }` | `200`, `403`, `404` |
| `PATCH` | `/api/v1/anomalies/{anomaly_id}` | `view_analytics` + `entitlement:anomalies` | `UpdateAnomalyStatusRequest { status: "acknowledged"|"dismissed"|"resolved" }` | `AnomalyResponse` | `200`, `403`, `404` |

### Domain 10: Proactive Insights & Stories

| Method | Path | Permission / Entitlement | Request Schema | Response Schema | Status Codes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `GET` | `/api/v1/stories` | `view_analytics` + `entitlement:proactive_stories` | Query: `space_id`, `story_type?`, `period_start?`, `cursor?`, `limit?` | `PaginatedResponse[ProactiveStoryCardResponse]` | `200`, `403` |
| `GET` | `/api/v1/stories/{story_id}` | `view_analytics` + `entitlement:proactive_stories` | — | `ProactiveStoryDetailResponse { id, space_id, story_type, period_start, period_end, headline, executive_summary, related_observations[], metrics_payload, verbatim_quotes[], is_pinned, published_at }` | `200`, `403`, `404` |
| `PATCH` | `/api/v1/stories/{story_id}/pin` | `view_analytics` + `entitlement:proactive_stories` | `PinStoryRequest { is_pinned: bool }` | `ProactiveStoryCardResponse` | `200`, `403` |

### Domain 11: Lyra Agent Conversational Copilot (SSE), Artifacts & ChatOps

| Method | Path | Permission / Entitlement | Request Schema | Response Schema | Status Codes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `GET` | `/api/v1/lyra/conversations` | `use_lyra_agent` + `entitlement:lyra_agent` | Query: `space_id?`, `cursor?`, `limit?` | `PaginatedResponse[LyraConversationSummary]` | `200`, `403` |
| `POST` | `/api/v1/lyra/conversations` | `use_lyra_agent` + `entitlement:lyra_agent` | `CreateConversationRequest { space_id?, title?, context_filter_dsl?: FilterDSL, seed_story_id?, seed_anomaly_id? }` | `LyraConversationDetail` | `201`, `403` |
| `GET` | `/api/v1/lyra/conversations/{conv_id}` | `use_lyra_agent` + `entitlement:lyra_agent` | — | `LyraConversationDetail { conversation, messages[], artifacts[] }` | `200`, `404` |
| `POST` | `/api/v1/lyra/conversations/{conv_id}/messages` | `use_lyra_agent` + `entitlement:lyra_agent` | `SendLyraMessageRequest { content: str (max 4000), override_filter_dsl?: FilterDSL, confirm_action_id?: UUID }` | **SSE Stream (`text/event-stream`):** events: `tool_start`, `tool_result`, `token`, `artifact`, `citations`, `action_confirmation_required`, `follow_ups`, `done` | `200 (SSE)`, `403`, `429` |
| `GET` | `/api/v1/lyra/artifacts/{artifact_id}` | `use_lyra_agent` (or valid `X-Share-Token`) | — | `LyraArtifactResponse { id, artifact_type, title, spec_payload, verified_citations[], created_at }` | `200`, `404` |
| `POST` | `/api/v1/bots/slack/events` | Slack Signing Secret HMAC | Slack Event/Slash Command Payload | Slack JSON Challenge / `200 OK` (async response via `response_url`) | `200`, `401` |
| `POST` | `/api/v1/bots/teams/messages` | Teams Bot Framework JWT | Teams Activity Payload | Teams Adaptive Card Response | `200`, `401` |

### Domain 12: Reports, Dashboards, External Share Links & Exports

| Method | Path | Permission / Entitlement | Request Schema | Response Schema | Status Codes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `GET` | `/api/v1/reports` | `view_analytics` | Query: `space_id?`, `cursor?`, `limit?` | `PaginatedResponse[ReportResponse]` | `200` |
| `POST` | `/api/v1/reports` | `manage_reports` (Free max 3 reports; `diverging_impact` requires Enterprise) | `CreateReportRequest { name, description?, space_id?, chart_type, metric_config, filter_dsl }` | `ReportResponse` | `201`, `403`, `422` |
| `PATCH` | `/api/v1/reports/{report_id}` | `manage_reports` | `UpdateReportRequest` | `ReportResponse` | `200`, `403`, `404` |
| `DELETE` | `/api/v1/reports/{report_id}` | `manage_reports` | — | `204 No Content` | `204`, `403` |
| `GET` | `/api/v1/dashboards` | `view_analytics` | Query: `space_id?` | `list[DashboardSummaryResponse]` | `200` |
| `POST` | `/api/v1/dashboards` | `manage_reports` (Free max 1 dashboard, 6 widgets) | `CreateDashboardRequest { name, description?, space_id?, visibility, default_filter_dsl?, widgets[] }` | `DashboardDetailResponse` | `201`, `403` |
| `GET` | `/api/v1/dashboards/{dashboard_id}` | `view_analytics` (or `X-Share-Token`) | — | `DashboardDetailResponse { dashboard, widgets[] }` | `200`, `404` |
| `PUT` | `/api/v1/dashboards/{dashboard_id}/layout` | `manage_reports` | `UpdateDashboardLayoutRequest { default_filter_dsl?, widgets: list[DashboardWidgetInput] }` | `DashboardDetailResponse` | `200`, `403`, `422` |
| `DELETE` | `/api/v1/dashboards/{dashboard_id}` | `manage_reports` | — | `204 No Content` | `204`, `403` |
| `POST` | `/api/v1/share-links` | `share_externally` + `entitlement:external_share` | `CreateShareLinkRequest { resource_type, resource_id, expires_at?, passcode? }` | `ShareLinkCreatedResponse { id, share_url, token_once, expires_at }` | `201`, `403` |
| `GET` | `/api/v1/share-links` | `share_externally` | — | `list[ShareLinkMetadataResponse]` | `200` |
| `DELETE` | `/api/v1/share-links/{link_id}` | `share_externally` | — | `204 No Content` (revokes immediately) | `204`, `404` |
| `GET` | `/api/v1/public/shared/{token}` | `X-Share-Passcode` if protected (No JWT) | — | `SharedResourcePayload` (strictly PII-stripped, read-only) | `200`, `401 (PASSCODE_REQUIRED)`, `404`, `410 (EXPIRED)` |
| `POST` | `/api/v1/exports` | `export_data` (`pdf` requires `entitlement:pdf_export`) | `CreateExportRequest { export_format: "csv"|"pdf", target_type, target_config }` | `ExportJobResponse { id, status: "queued", created_at }` | `202`, `403` |
| `GET` | `/api/v1/exports/{export_id}` | `export_data` | — | `ExportJobResponse { id, status, row_count?, signed_download_url? (15 min TTL), error_message? }` | `200`, `404` |

### Domain 13: Workflows, Digests, Alerts & Issue Tracker Actions

| Method | Path | Permission / Entitlement | Request Schema | Response Schema | Status Codes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `GET` | `/api/v1/workflows` | `manage_workflows` + `entitlement:workflows` | — | `list[WorkflowResponse]` | `200`, `403` |
| `POST` | `/api/v1/workflows` | `manage_workflows` + `entitlement:workflows` | `CreateWorkflowRequest { name, space_id?, trigger_type, trigger_config, action_type, action_config, action_secret?, is_enabled }` | `WorkflowResponse` | `201`, `403`, `422` |
| `PATCH` | `/api/v1/workflows/{workflow_id}` | `manage_workflows` + `entitlement:workflows` | `UpdateWorkflowRequest` | `WorkflowResponse` | `200`, `403`, `404` |
| `DELETE` | `/api/v1/workflows/{workflow_id}` | `manage_workflows` + `entitlement:workflows` | — | `204 No Content` | `204`, `403` |
| `POST` | `/api/v1/workflows/{workflow_id}/test` | `manage_workflows` + `entitlement:workflows` | — | `WorkflowRunResponse` (dispatches live test payload) | `202`, `403` |
| `GET` | `/api/v1/workflows/{workflow_id}/runs` | `manage_workflows` + `entitlement:workflows` | Query: `cursor?`, `limit?` | `PaginatedResponse[WorkflowRunResponse]` | `200` |
| `POST` | `/api/v1/integrations/tickets` | `manage_workflows` + `entitlement:workflows` | `CreateExternalTicketRequest { provider: "jira"|"linear", project_key, observation_id?, anomaly_id?, title?, description_override?, include_quote_count: int = 3 }` | `ExternalTicketCreatedResponse { provider, ticket_key, ticket_url, linked_resource_id }` | `201`, `403`, `502` |
| `PUT` | `/api/v1/alert-subscriptions` | Authenticated member | `UpsertAlertSubscriptionRequest { space_id?, event_types[], channels[] }` | `AlertSubscriptionResponse` | `200` |

### Domain 14: GDPR/CCPA Erasure, Audit Logs & AI Governance

| Method | Path | Permission / Entitlement | Request Schema | Response Schema | Status Codes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `POST` | `/api/v1/gdpr/erasure-requests` | `manage_gdpr` + `enterprise` | `CreateGdprErasureRequest { subject_identifier_type: "author_external_id"|"email_hash"|"feedback_ids", subject_identifier_value: str | list[UUID] }` | `GdprErasureStatusResponse { id, status: "queued", requested_at }` | `202`, `403`, `422` |
| `GET` | `/api/v1/gdpr/erasure-requests` | `manage_gdpr` | Query: `cursor?`, `limit?` | `PaginatedResponse[GdprErasureStatusResponse]` | `200`, `403` |
| `GET` | `/api/v1/gdpr/erasure-requests/{req_id}/certificate` | `manage_gdpr` | — | `GdprComplianceCertificateResponse { request_id, completed_at, items_deleted_pg, vectors_deleted_chroma, storage_objects_deleted, verification_hash }` | `200`, `404`, `409 (NOT_COMPLETED)` |
| `GET` | `/api/v1/audit-logs` | `view_audit_logs` | Query: `action?`, `actor_id?`, `resource_type?`, `date_from?`, `date_to?`, `cursor?`, `limit?` | `PaginatedResponse[AuditLogResponse]` | `200`, `403` |
| `GET` | `/api/v1/governance/ai-overview` | `view_audit_logs` + `enterprise` | — | `AiGovernanceOverviewResponse { active_taxonomy_version, pinned_models, prompt_versions[], override_rate_30d, pii_mode, zero_cross_tenant_training: true, recent_mcp_calls_count }` | `200`, `403` |
| `GET` | `/api/v1/governance/mcp-logs` | `view_audit_logs` + `entitlement:mcp_server` | Query: `tool_name?`, `status?`, `date_from?`, `cursor?`, `limit?` | `PaginatedResponse[McpAuditLogResponse]` | `200`, `403` |

---

## 4. MCP (Model Context Protocol) Server Specification (`/mcp/v1`)

Mounted directly in FastAPI using the official Python `mcp` SDK (`Streamable HTTP` at `POST /mcp/v1` and `SSE` at `GET /mcp/v1/sse`). All calls authenticate via OAuth 2.1 Bearer JWT or `cm_mcp_*` API key, require `entitlement:mcp_server`, enforce `allowed_space_ids`, log to `mcp_audit_logs`, and return deterministic structured JSON.

### Canonical 7 MCP Tools

#### Tool 1: `list_spaces`
- **Required Scope:** `mcp_read`
- **Input JSON Schema:**
  ```json
  { "type": "object", "properties": { "include_volume_30d": { "type": "boolean", "default": true } }, "additionalProperties": false }
  ```
- **Output JSON Schema:**
  ```json
  { "spaces": [{ "space_id": "uuid", "name": "string", "description": "string", "volume_30d": 4812, "proactive_insights_enabled": true }] }
  ```

#### Tool 2: `get_metrics`
- **Required Scope:** `mcp_read`
- **Input JSON Schema:**
  ```json
  {
    "type": "object",
    "required": ["metrics", "date_from", "date_to"],
    "properties": {
      "space_id": { "type": "string", "format": "uuid" },
      "metrics": { "type": "array", "items": { "enum": ["nps", "csat", "ces", "average_score", "response_volume", "net_sentiment", "sentiment_distribution", "positivity_index", "negativity_index"] }, "minItems": 1 },
      "date_from": { "type": "string", "format": "date-time" },
      "date_to": { "type": "string", "format": "date-time" },
      "data_types": { "type": "array", "items": { "type": "string" } },
      "theme_ids": { "type": "array", "items": { "type": "string", "format": "uuid" } },
      "compare_mode": { "enum": ["none", "previous_period", "wow", "mom", "qoq", "yoy"], "default": "previous_period" }
    }
  }
  ```
- **Output:** Exact `MetricsQueryResponse` JSON (with sample sizes, deltas, and p-values; returns JSON-RPC `-32602` if `average_score` requested without a single `data_type`).

#### Tool 3: `run_impact_analysis`
- **Required Scope:** `mcp_read`
- **Input JSON Schema:**
  ```json
  {
    "type": "object",
    "required": ["target_metric", "date_from", "date_to"],
    "properties": {
      "space_id": { "type": "string", "format": "uuid" },
      "target_metric": { "enum": ["nps", "net_sentiment", "average_score"] },
      "date_from": { "type": "string", "format": "date-time" },
      "date_to": { "type": "string", "format": "date-time" },
      "data_types": { "type": "array", "items": { "type": "string" } },
      "compare_mode": { "enum": ["none", "previous_period", "wow", "mom", "qoq", "yoy"], "default": "previous_period" },
      "top_n": { "type": "integer", "minimum": 1, "maximum": 30, "default": 10 }
    }
  }
  ```
- **Output:** Exact `ImpactAnalysisResponse` JSON (including `conservation_check_sum = 200.0` for NPS/Net Sentiment and independent positive/negative theme impacts).

#### Tool 4: `search_observations`
- **Required Scope:** `mcp_read`
- **Input JSON Schema:**
  ```json
  {
    "type": "object",
    "properties": {
      "space_id": { "type": "string", "format": "uuid" },
      "query": { "type": "string", "maxLength": 500 },
      "observation_type": { "enum": ["issue", "praise"] },
      "theme_ids": { "type": "array", "items": { "type": "string", "format": "uuid" } },
      "date_from": { "type": "string", "format": "date-time" },
      "date_to": { "type": "string", "format": "date-time" },
      "sort_by": { "enum": ["relevance", "volume", "trend_wow"], "default": "volume" },
      "limit": { "type": "integer", "minimum": 1, "maximum": 25, "default": 10 }
    }
  }
  ```
- **Output:** Ranked active Observations (`observation_id`, `title`, `summary`, `observation_type`, `snippet_count`, `trend_wow_pct`, `linked_themes[]`).

#### Tool 5: `get_verbatim_quotes`
- **Required Scope:** `mcp_read`
- **Input JSON Schema:**
  ```json
  {
    "type": "object",
    "properties": {
      "space_id": { "type": "string", "format": "uuid" },
      "observation_id": { "type": "string", "format": "uuid" },
      "theme_id": { "type": "string", "format": "uuid" },
      "sentiment": { "enum": ["positive", "neutral", "negative"] },
      "semantic_query": { "type": "string", "maxLength": 300 },
      "date_from": { "type": "string", "format": "date-time" },
      "date_to": { "type": "string", "format": "date-time" },
      "limit": { "type": "integer", "minimum": 1, "maximum": 25, "default": 8 }
    }
  }
  ```
- **Output:** Verified, PII-redacted snippets (`snippet_id`, `feedback_id`, `snippet_text`, `parent_excerpt`, `sentiment`, `score`, `data_type`, `created_at`, `deep_link_url`).

#### Tool 6: `summarize_theme`
- **Required Scope:** `mcp_read`
- **Input JSON Schema:**
  ```json
  {
    "type": "object",
    "required": ["theme_id", "date_from", "date_to"],
    "properties": {
      "space_id": { "type": "string", "format": "uuid" },
      "theme_id": { "type": "string", "format": "uuid" },
      "date_from": { "type": "string", "format": "date-time" },
      "date_to": { "type": "string", "format": "date-time" }
    }
  }
  ```
- **Output:** Structured grounded synthesis (`theme_name`, `mention_volume`, `net_sentiment`, `impact_summary`, `top_issue_observations[]`, `top_praise_observations[]`, `verified_quotes[]`).

#### Tool 7: `create_external_ticket`
- **Required Scope:** `mcp_act` (rate-limited: 20 calls/hour/token)
- **Input JSON Schema:**
  ```json
  {
    "type": "object",
    "required": ["provider", "project_key", "observation_id", "idempotency_key"],
    "properties": {
      "provider": { "enum": ["jira", "linear"] },
      "project_key": { "type": "string", "minLength": 1, "maxLength": 32 },
      "observation_id": { "type": "string", "format": "uuid" },
      "title_override": { "type": "string", "maxLength": 200 },
      "include_quote_count": { "type": "integer", "minimum": 1, "maximum": 5, "default": 3 },
      "idempotency_key": { "type": "string", "minLength": 8, "maxLength": 128 }
    }
  }
  ```
- **Output:** `{ "provider": "jira", "ticket_key": "PROD-4821", "ticket_url": "https://...", "attached_snippet_ids": ["uuid1", "uuid2", "uuid3"] }`.

### MCP JSON-RPC Error Mapping
- `-32001`: Invalid or revoked OAuth/API key (`UNAUTHORIZED`)
- `-32002`: Missing required scope `mcp_read` / `mcp_act` or unauthorized `space_id` (`PERMISSION_DENIED`)
- `-32003`: Organization not on Enterprise plan (`PLAN_UPGRADE_REQUIRED`)
- `-32004`: Tool rate limit exceeded (`RATE_LIMIT_EXCEEDED`)
- `-32602`: Invalid parameters or violated metric guardrail (e.g., `SINGLE_DATA_TYPE_REQUIRED`)
