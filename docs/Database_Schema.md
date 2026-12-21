# Database & Vector Store Schema Specification (`Database_Schema.md`)

> **Document Scope:** Production-ready Supabase PostgreSQL 15+ relational schema (all 54 tables across 7 domains), partitioning & indexing strategies, integrity triggers, Row-Level Security (RLS) policies, and ChromaDB Vector Store collection/metadata schemas with dual-write reconciliation and GDPR hard-delete synchronization.
>
> **Cross-References:** [features.md](./features.md) | [Architecture.md](./Architecture.md) | [API_Contract.md](./API_Contract.md) | [AI_ML_Pipeline.md](./AI_ML_Pipeline.md) | [Verification_Audit_QA.md](./Verification_Audit_QA.md)

---

## 1. Complete Domain Entity-Relationship Diagram (Mermaid)

```mermaid
erDiagram
    organizations ||--|| plan_subscriptions : "has active plan"
    organizations ||--o{ usage_quotas : "tracks monthly usage"
    organizations ||--o{ organization_members : "has members"
    users ||--o{ organization_members : "belongs to"
    organizations ||--o{ roles : "defines"
    roles ||--o{ role_permissions : "grants"
    permissions ||--o{ role_permissions : "mapped in"
    roles ||--o{ organization_members : "assigned to"
    organizations ||--o{ spaces : "scopes"
    spaces ||--o{ space_rules : "filtered by"
    spaces ||--o{ space_members : "access control"
    organizations ||--o{ api_keys : "issues"
    organizations ||--o{ audit_logs : "records"
    organizations ||--o{ gdpr_deletion_requests : "processes"

    organizations ||--o{ data_sources : "owns"
    data_sources ||--o| integrations : "configured by"
    integrations ||--o{ connector_sync_runs : "executes"
    integrations ||--o{ webhook_events : "receives"
    organizations ||--o{ job_queue : "enqueues"
    organizations ||--o{ job_dead_letters : "quarantines"

    data_sources ||--o{ feedback_items : "ingests"
    feedback_items ||--o| feedback_translations : "translated in"
    feedback_items ||--o{ feedback_pii_redactions : "vaulted PII"
    feedback_items ||--o| feedback_attributes : "enriched with"
    organizations ||--o{ attribute_definitions : "registers schema"

    organizations ||--o{ taxonomy_versions : "pins"
    taxonomy_versions ||--o{ categories : "contains"
    categories ||--o{ themes : "groups"
    themes ||--o{ theme_rules : "defined by"
    feedback_items ||--o{ feedback_theme_mentions : "classified as"
    themes ||--o{ feedback_theme_mentions : "assigned to"
    organizations ||--o{ observations : "clusters"
    observations ||--o{ observation_themes : "linked to (>=1)"
    themes ||--o{ observation_themes : "parents"
    observations ||--o{ observation_snippets : "evidenced by"
    feedback_items ||--o{ observation_snippets : "highlights span"
    observations ||--o{ observation_merge_history : "merge audit"
    organizations ||--o{ ai_model_prompts : "governs prompts"

    organizations ||--o{ daily_metric_rollups : "pre-aggregates"
    organizations ||--o{ daily_theme_rollups : "pre-aggregates themes"
    organizations ||--o{ impact_analysis_cache : "caches impact"
    organizations ||--o{ anomalies : "detects"

    spaces ||--o{ proactive_stories : "publishes"
    proactive_stories ||--o{ story_observations : "highlights"
    observations ||--o{ story_observations : "featured in"
    organizations ||--o{ lyra_conversations : "hosts chats"
    lyra_conversations ||--o{ lyra_messages : "contains turns"
    lyra_conversations ||--o{ lyra_artifacts : "produces"
    organizations ||--o{ mcp_audit_logs : "audits MCP"

    organizations ||--o{ reports : "saves"
    organizations ||--o{ dashboards : "composes"
    dashboards ||--o{ dashboard_widgets : "arranges"
    reports ||--o{ dashboard_widgets : "rendered in"
    organizations ||--o{ share_links : "shares externally"
    organizations ||--o{ export_jobs : "exports"
    organizations ||--o{ workflows : "automates"
    workflows ||--o{ workflow_runs : "logs runs"
    organizations ||--o{ alert_subscriptions : "subscribes"
    organizations ||--o{ rate_limit_counters : "throttles"
```

---

## 2. Required PostgreSQL Extensions & Shared Enums

```sql
CREATE EXTENSION IF NOT EXISTS "pgcrypto";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";
CREATE EXTENSION IF NOT EXISTS "pg_cron";
CREATE EXTENSION IF NOT EXISTS "btree_gin";
CREATE EXTENSION IF NOT EXISTS "supabase_vault";

CREATE TYPE plan_tier_enum AS ENUM ('free', 'enterprise');
CREATE TYPE quota_status_enum AS ENUM ('active', 'warning', 'grace_overage', 'halted');
CREATE TYPE data_type_enum AS ENUM (
    'nps', 'csat', 'ces', 'custom_survey', 'support_ticket', 'live_chat',
    'app_review', 'product_review', 'public_review', 'social_post',
    'community_post', 'call_transcript', 'crm_note', 'in_app_feedback', 'custom'
);
CREATE TYPE channel_category_enum AS ENUM (
    'survey', 'support', 'review', 'social', 'voice', 'crm_analytics', 'csv_upload', 'api', 'webhook'
);
CREATE TYPE sentiment_enum AS ENUM ('positive', 'neutral', 'negative');
CREATE TYPE observation_type_enum AS ENUM ('issue', 'praise');
CREATE TYPE observation_status_enum AS ENUM ('active', 'merged', 'archived');
CREATE TYPE processing_status_enum AS ENUM (
    'pending', 'transcribing', 'redacting', 'translating', 'classifying',
    'clustering', 'completed', 'quota_halted', 'failed'
);
CREATE TYPE vector_sync_status_enum AS ENUM ('pending', 'synced', 'delete_pending', 'failed');
CREATE TYPE anomaly_severity_enum AS ENUM ('low', 'medium', 'high', 'critical');
CREATE TYPE story_type_enum AS ENUM ('top_issues', 'top_praises', 'growing_issues', 'feature_requests');
CREATE TYPE job_status_enum AS ENUM ('pending', 'running', 'completed', 'failed', 'dead_letter');
```

---

## 3. Complete PostgreSQL Table Specifications (54 Tables)

### Domain A: Tenancy, Billing & IAM (14 Tables)

#### 1. `organizations`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | Canonical tenant ID |
| `name` | `TEXT` | `NOT NULL` | Organization display name |
| `slug` | `TEXT` | `NOT NULL UNIQUE` | URL-safe tenant identifier |
| `default_timezone` | `TEXT` | `NOT NULL DEFAULT 'UTC'` | IANA timezone for digests/stories |
| `require_mfa` | `BOOLEAN` | `NOT NULL DEFAULT FALSE` | Enforces Supabase `aal2` MFA on login |
| `sso_enabled` | `BOOLEAN` | `NOT NULL DEFAULT FALSE` | Enterprise SAML 2.0 / OIDC enabled |
| `sso_provider_id` | `TEXT` | `NULL` | Supabase Auth SSO provider reference |
| `verified_domains` | `TEXT[]` | `NOT NULL DEFAULT '{}'` | Verified email domains for SSO routing |
| `pii_mode` | `TEXT` | `NOT NULL DEFAULT 'irreversible_mask' CHECK (pii_mode IN ('irreversible_mask','reversible_vault'))` | Privacy storage policy (`F-03.4`) |
| `pii_allowlist` | `TEXT[]` | `NOT NULL DEFAULT '{}'` | Brand/product terms exempted from `PERSON` NER |
| `active_taxonomy_version_id` | `UUID` | `NULL` | FK added post-`taxonomy_versions` creation |
| `data_watermark` | `BIGINT` | `NOT NULL DEFAULT 0` | Monotonic counter bumped on rollup/curation change for L1 cache invalidation |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Indexes:** `UNIQUE (slug)`, `GIN (verified_domains)`.

#### 2. `plan_subscriptions`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL UNIQUE REFERENCES organizations(id) ON DELETE CASCADE` | 1:1 active subscription |
| `plan_tier` | `plan_tier_enum` | `NOT NULL DEFAULT 'free'` | `'free'` or `'enterprise'` |
| `monthly_feedback_limit` | `INTEGER` | `NOT NULL DEFAULT 1000 CHECK (monthly_feedback_limit > 0)` | Free=1000; Enterprise=contract limit |
| `hard_cap_enabled` | `BOOLEAN` | `NOT NULL DEFAULT TRUE` | Free=TRUE; Enterprise=configurable |
| `grace_overage_pct` | `SMALLINT` | `NOT NULL DEFAULT 0 CHECK (grace_overage_pct BETWEEN 0 AND 50)` | Free=0; Enterprise=10 default |
| `max_users` | `INTEGER` | `NULL` | Free=20; Enterprise=NULL (unlimited) |
| `max_active_sources` | `INTEGER` | `NULL` | Free=1; Enterprise=NULL (unlimited) |
| `max_custom_attributes` | `INTEGER` | `NULL` | Free=5; Enterprise=NULL (unlimited) |
| `observation_lookback_days` | `INTEGER` | `NULL` | Free=90; Enterprise=NULL (unlimited) |
| `max_saved_reports` | `INTEGER` | `NULL` | Free=3; Enterprise=NULL |
| `max_dashboards` | `INTEGER` | `NULL` | Free=1; Enterprise=NULL |
| `entitlements` | `JSONB` | `NOT NULL DEFAULT '{}'::jsonb` | Feature flags (`impact_analysis`, `anomalies`, `spaces`, `proactive_stories`, `lyra_agent`, `mcp_server`, `workflows`, `custom_themes`, `sso`, `reversible_pii`, `external_share`, `pdf_export`, `semantic_search`, `ingestion_api`) |
| `billing_cycle_anchor` | `DATE` | `NOT NULL DEFAULT CURRENT_DATE` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

#### 3. `usage_quotas`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `period_month` | `DATE` | `NOT NULL` | Always 1st of UTC month (`YYYY-MM-01`) |
| `monthly_limit` | `INTEGER` | `NOT NULL` | Snapshot of active plan limit |
| `items_ingested` | `INTEGER` | `NOT NULL DEFAULT 0 CHECK (items_ingested >= 0)` | Atomic counter (excludes exact duplicates) |
| `items_halted` | `INTEGER` | `NOT NULL DEFAULT 0 CHECK (items_halted >= 0)` | Quarantined items over cap |
| `llm_tokens_used` | `BIGINT` | `NOT NULL DEFAULT 0` | Monthly LLM token consumption telemetry |
| `status` | `quota_status_enum` | `NOT NULL DEFAULT 'active'` | `'active'|'warning'|'grace_overage'|'halted'` |
| `warning_notified_at` | `TIMESTAMPTZ` | `NULL` | Set at 80% threshold |
| `halted_at` | `TIMESTAMPTZ` | `NULL` | Set on 100% Free cap breach |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints & Indexes:** `UNIQUE (organization_id, period_month)`, `INDEX idx_usage_quotas_org_month (organization_id, period_month DESC)`.

#### 4. `users`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE` | Mirrors Supabase Auth user UUID |
| `email` | `TEXT` | `NOT NULL UNIQUE` | Lowercased canonical email |
| `full_name` | `TEXT` | `NOT NULL` | |
| `avatar_url` | `TEXT` | `NULL` | |
| `mfa_enrolled` | `BOOLEAN` | `NOT NULL DEFAULT FALSE` | Synced from Supabase Auth factors |
| `last_seen_at` | `TIMESTAMPTZ` | `NULL` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

#### 5. `roles`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NULL REFERENCES organizations(id) ON DELETE CASCADE` | `NULL` for global built-in roles (`owner`, `admin`, `editor`, `viewer`) |
| `slug` | `TEXT` | `NOT NULL` | e.g., `'owner'`, `'admin'`, `'editor'`, `'viewer'`, `'cx_analyst_eu'` |
| `name` | `TEXT` | `NOT NULL` | Display name |
| `description` | `TEXT` | `NULL` | |
| `is_system` | `BOOLEAN` | `NOT NULL DEFAULT FALSE` | Prevents editing/deleting built-in roles |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints:** `UNIQUE NULLS NOT DISTINCT (organization_id, slug)`.

#### 6. `permissions`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `slug` | `TEXT` | `PRIMARY KEY` | Exact 21 canonical slugs from `features.md` Section 2 |
| `category` | `TEXT` | `NOT NULL` | Grouping for RBAC matrix UI |
| `description` | `TEXT` | `NOT NULL` | |

#### 7. `role_permissions`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `role_id` | `UUID` | `NOT NULL REFERENCES roles(id) ON DELETE CASCADE` | |
| `permission_slug` | `TEXT` | `NOT NULL REFERENCES permissions(slug) ON DELETE CASCADE` | |

- **Constraints:** `PRIMARY KEY (role_id, permission_slug)`.

#### 8. `organization_members`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `user_id` | `UUID` | `NOT NULL REFERENCES users(id) ON DELETE CASCADE` | |
| `role_id` | `UUID` | `NOT NULL REFERENCES roles(id) ON DELETE RESTRICT` | |
| `restricted_to_assigned_spaces` | `BOOLEAN` | `NOT NULL DEFAULT FALSE` | If TRUE, member sees ONLY Spaces in `space_members` |
| `allowed_source_ids` | `UUID[]` | `NULL` | `NULL` = all org sources; array = explicit source ACL |
| `status` | `TEXT` | `NOT NULL DEFAULT 'active' CHECK (status IN ('invited','active','suspended'))` | |
| `invited_by` | `UUID` | `NULL REFERENCES users(id) ON DELETE SET NULL` | |
| `joined_at` | `TIMESTAMPTZ` | `NULL` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints & Indexes:** `UNIQUE (organization_id, user_id)`, `INDEX idx_org_members_user (user_id)`.

#### 9. `spaces`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `name` | `TEXT` | `NOT NULL` | e.g., `"All Feedback"`, `"Mobile App — EU"` |
| `description` | `TEXT` | `NULL` | |
| `is_default` | `BOOLEAN` | `NOT NULL DEFAULT FALSE` | Auto-created default Space per org |
| `proactive_insights_enabled` | `BOOLEAN` | `NOT NULL DEFAULT TRUE` | Controls weekly/quarterly Story generation |
| `created_by` | `UUID` | `NULL REFERENCES users(id) ON DELETE SET NULL` | |
| `archived_at` | `TIMESTAMPTZ` | `NULL` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints:** `UNIQUE (organization_id, name) WHERE archived_at IS NULL`.

#### 10. `space_rules`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `space_id` | `UUID` | `NOT NULL REFERENCES spaces(id) ON DELETE CASCADE` | |
| `filter_dsl` | `JSONB` | `NOT NULL DEFAULT '{}'::jsonb` | Canonical Filter DSL defining Space scope |
| `version` | `INTEGER` | `NOT NULL DEFAULT 1` | Incremented on rule change |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints:** `UNIQUE (space_id)`.

#### 11. `space_members`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `space_id` | `UUID` | `NOT NULL REFERENCES spaces(id) ON DELETE CASCADE` | |
| `user_id` | `UUID` | `NOT NULL REFERENCES users(id) ON DELETE CASCADE` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints:** `PRIMARY KEY (space_id, user_id)`, `INDEX idx_space_members_org_user (organization_id, user_id)`.

#### 12. `api_keys`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `name` | `TEXT` | `NOT NULL` | Human label |
| `key_type` | `TEXT` | `NOT NULL CHECK (key_type IN ('ingestion','mcp','admin_api'))` | |
| `key_prefix` | `TEXT` | `NOT NULL` | First 12 chars (`cm_live_xxxx` / `cm_mcp_xxxx`) |
| `key_hash` | `TEXT` | `NOT NULL UNIQUE` | `SHA-256` hex digest of raw secret |
| `scopes` | `TEXT[]` | `NOT NULL` | e.g., `{'ingest:write'}` or `{'mcp_read','mcp_act'}` |
| `allowed_space_ids` | `UUID[]` | `NULL` | `NULL` = all org spaces |
| `created_by` | `UUID` | `NULL REFERENCES users(id) ON DELETE SET NULL` | |
| `last_used_at` | `TIMESTAMPTZ` | `NULL` | |
| `expires_at` | `TIMESTAMPTZ` | `NULL` | |
| `revoked_at` | `TIMESTAMPTZ` | `NULL` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Indexes:** `UNIQUE (key_hash)`, `INDEX idx_api_keys_org_active (organization_id) WHERE revoked_at IS NULL`.

#### 13. `audit_logs` *(Partitioned Monthly by `created_at`)*
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `NOT NULL DEFAULT gen_random_uuid()` | Part of composite PK |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `actor_id` | `UUID` | `NULL` | User ID or API Key ID |
| `actor_type` | `TEXT` | `NOT NULL CHECK (actor_type IN ('user','api_key','mcp','system'))` | |
| `action` | `TEXT` | `NOT NULL` | e.g., `observation.merged`, `pii.revealed`, `gdpr.erased`, `theme.created` |
| `resource_type` | `TEXT` | `NOT NULL` | Table/entity name |
| `resource_id` | `TEXT` | `NULL` | Target UUID/identifier |
| `before_state` | `JSONB` | `NULL` | Sanitized pre-mutation snapshot |
| `after_state` | `JSONB` | `NULL` | Sanitized post-mutation snapshot |
| `ip_address` | `INET` | `NULL` | |
| `user_agent` | `TEXT` | `NULL` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | Partition key |

- **Partitioning & Constraints:** `PARTITION BY RANGE (created_at)`, `PRIMARY KEY (id, created_at)`, `INDEX idx_audit_org_time (organization_id, created_at DESC)`, `INDEX idx_audit_action (organization_id, action, created_at DESC)`.

#### 14. `gdpr_deletion_requests`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `requested_by` | `UUID` | `NULL REFERENCES users(id) ON DELETE SET NULL` | |
| `subject_identifier_type` | `TEXT` | `NOT NULL CHECK (subject_identifier_type IN ('author_external_id','email_hash','feedback_ids'))` | |
| `subject_identifier_hash` | `TEXT` | `NOT NULL` | SHA-256 of requested subject identifier (never stores raw email post-erasure) |
| `status` | `TEXT` | `NOT NULL DEFAULT 'queued' CHECK (status IN ('queued','processing','completed','failed'))` | |
| `items_deleted_pg` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `vectors_deleted_chroma` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `storage_objects_deleted` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `verification_hash` | `TEXT` | `NULL` | Tamper-evident SHA-256 compliance receipt |
| `error_message` | `TEXT` | `NULL` | |
| `requested_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |
| `completed_at` | `TIMESTAMPTZ` | `NULL` | |

---

### Domain B: Ingestion, Connectors & Native Job Queue (6 Tables)

#### 15. `data_sources`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `name` | `TEXT` | `NOT NULL` | e.g., `"Zendesk Production Support"` |
| `slug` | `TEXT` | `NOT NULL` | Used by Ingestion API |
| `channel_category` | `channel_category_enum` | `NOT NULL` | |
| `connector_key` | `TEXT` | `NOT NULL` | Matches `BaseConnector.connector_key` or `'csv'`/`'rest_api'` |
| `default_data_type` | `data_type_enum` | `NOT NULL` | |
| `score_scale_min` | `NUMERIC(6,2)` | `NULL` | e.g., `0` for NPS, `1` for 5-star review |
| `score_scale_max` | `NUMERIC(6,2)` | `NULL` | e.g., `10` for NPS, `5` for 5-star review |
| `is_active` | `BOOLEAN` | `NOT NULL DEFAULT TRUE` | Counts against Free tier `max_active_sources = 1` |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints:** `UNIQUE (organization_id, slug)`.

#### 16. `integrations`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `data_source_id` | `UUID` | `NOT NULL UNIQUE REFERENCES data_sources(id) ON DELETE CASCADE` | |
| `connector_key` | `TEXT` | `NOT NULL` | |
| `vault_secret_id` | `UUID` | `NULL` | Reference to encrypted JSON credentials in `vault.secrets` |
| `webhook_secret_vault_id` | `UUID` | `NULL` | Reference to HMAC secret in `vault.secrets` |
| `config` | `JSONB` | `NOT NULL DEFAULT '{}'::jsonb` | Non-secret settings (subdomain, survey IDs, app ID, field mapping) |
| `sync_cursor` | `JSONB` | `NULL` | Incremental checkpoint cursor |
| `poll_interval_minutes` | `INTEGER` | `NOT NULL DEFAULT 15 CHECK (poll_interval_minutes >= 5)` | |
| `next_sync_at` | `TIMESTAMPTZ` | `NULL` | Picked up by `pg_cron` |
| `last_sync_at` | `TIMESTAMPTZ` | `NULL` | |
| `health_status` | `TEXT` | `NOT NULL DEFAULT 'healthy' CHECK (health_status IN ('healthy','degraded','auth_expired','paused'))` | |
| `last_error` | `TEXT` | `NULL` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Indexes:** `INDEX idx_integrations_next_sync (next_sync_at) WHERE health_status IN ('healthy','degraded')`.

#### 17. `connector_sync_runs`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `integration_id` | `UUID` | `NOT NULL REFERENCES integrations(id) ON DELETE CASCADE` | |
| `trigger_type` | `TEXT` | `NOT NULL CHECK (trigger_type IN ('scheduled','manual','csv_upload','webhook'))` | |
| `status` | `TEXT` | `NOT NULL CHECK (status IN ('running','succeeded','partial','failed','quota_halted'))` | |
| `items_fetched` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `items_inserted` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `items_duplicated` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `items_rejected` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `error_report_storage_path` | `TEXT` | `NULL` | Downloadable row-error CSV in Supabase Storage |
| `started_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |
| `finished_at` | `TIMESTAMPTZ` | `NULL` | |

- **Indexes:** `INDEX idx_sync_runs_integration (integration_id, started_at DESC)`.

#### 18. `webhook_events`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `integration_id` | `UUID` | `NOT NULL REFERENCES integrations(id) ON DELETE CASCADE` | |
| `provider_event_id` | `TEXT` | `NULL` | Replay dedup key |
| `signature_valid` | `BOOLEAN` | `NOT NULL` | |
| `headers` | `JSONB` | `NOT NULL DEFAULT '{}'::jsonb` | Redacted auth headers |
| `payload` | `JSONB` | `NOT NULL` | Raw inbound body (purged after 30 days) |
| `processed_at` | `TIMESTAMPTZ` | `NULL` | |
| `received_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints:** `UNIQUE (integration_id, provider_event_id) WHERE provider_event_id IS NOT NULL`.

#### 19. `job_queue`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `BIGINT` | `GENERATED ALWAYS AS IDENTITY PRIMARY KEY` | Fast sequential B-tree |
| `organization_id` | `UUID` | `NULL REFERENCES organizations(id) ON DELETE CASCADE` | `NULL` only for global maintenance jobs |
| `queue_name` | `TEXT` | `NOT NULL CHECK (queue_name IN ('ingestion','nlp_pipeline','analytics','workflows'))` | Worker lane |
| `job_type` | `TEXT` | `NOT NULL` | Handler dispatch key |
| `idempotency_key` | `TEXT` | `NULL` | Prevents duplicate pending/running jobs |
| `payload` | `JSONB` | `NOT NULL DEFAULT '{}'::jsonb` | |
| `status` | `job_status_enum` | `NOT NULL DEFAULT 'pending'` | |
| `priority` | `SMALLINT` | `NOT NULL DEFAULT 50 CHECK (priority BETWEEN 1 AND 100)` | Higher = earlier claim |
| `attempts` | `SMALLINT` | `NOT NULL DEFAULT 0` | |
| `max_attempts` | `SMALLINT` | `NOT NULL DEFAULT 5` | |
| `run_after` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | Backoff / delayed execution |
| `locked_by` | `TEXT` | `NULL` | Worker container instance ID |
| `locked_at` | `TIMESTAMPTZ` | `NULL` | |
| `lease_expires_at` | `TIMESTAMPTZ` | `NULL` | Extended by worker heartbeat |
| `last_error` | `TEXT` | `NULL` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Indexes:**
  - `INDEX idx_job_queue_claim (queue_name, priority DESC, run_after ASC, created_at ASC) WHERE status = 'pending'`
  - `INDEX idx_job_queue_lease (lease_expires_at) WHERE status = 'running'`
  - `UNIQUE INDEX idx_job_queue_idempotency (organization_id, idempotency_key) WHERE idempotency_key IS NOT NULL AND status IN ('pending','running')`

#### 20. `job_dead_letters`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `BIGINT` | `GENERATED ALWAYS AS IDENTITY PRIMARY KEY` | |
| `original_job_id` | `BIGINT` | `NOT NULL` | |
| `organization_id` | `UUID` | `NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `queue_name` | `TEXT` | `NOT NULL` | |
| `job_type` | `TEXT` | `NOT NULL` | |
| `payload` | `JSONB` | `NOT NULL` | |
| `attempts` | `SMALLINT` | `NOT NULL` | |
| `final_error` | `TEXT` | `NOT NULL` | |
| `failed_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |
| `replayed_at` | `TIMESTAMPTZ` | `NULL` | Set if manually re-enqueued by ops |

---

### Domain C: Core Feedback & Enrichment (5 Tables)

#### 21. `feedback_items` *(Partitioned Monthly by `created_at`)*
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `NOT NULL DEFAULT gen_random_uuid()` | Part of composite PK |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `data_source_id` | `UUID` | `NOT NULL REFERENCES data_sources(id) ON DELETE CASCADE` | |
| `data_type` | `data_type_enum` | `NOT NULL` | |
| `external_id` | `TEXT` | `NULL` | Source record ID |
| `content_hash` | `TEXT` | `NOT NULL` | Exact dedup SHA-256 |
| `author_external_id` | `TEXT` | `NULL` | Anonymized/hashed external customer ref for GDPR lookup |
| `author_email_hash` | `TEXT` | `NULL` | SHA-256(lowercase(email)) for GDPR lookup without storing raw email |
| `original_text` | `TEXT` | `NULL` | PII-redacted text in source language |
| `normalized_text` | `TEXT` | `NULL` | Cleaned English text (if English, same as normalized original; if foreign, mirrors `feedback_translations.translated_text`) |
| `has_text` | `BOOLEAN` | `NOT NULL DEFAULT FALSE` | FALSE for score-only NPS/CSAT responses |
| `detected_language` | `TEXT` | `NOT NULL DEFAULT 'en'` | ISO 639-1/639-3 code |
| `language_confidence` | `REAL` | `NULL` | `[0.0, 1.0]` |
| `score` | `NUMERIC(8,2)` | `NULL` | Raw survey/review score |
| `score_scale_min` | `NUMERIC(6,2)` | `NULL` | |
| `score_scale_max` | `NUMERIC(6,2)` | `NULL` | |
| `overall_sentiment` | `sentiment_enum` | `NULL` | Aggregated dominant sentiment across theme mentions |
| `is_duplicate` | `BOOLEAN` | `NOT NULL DEFAULT FALSE` | Flagged by fuzzy dedup (`F-03.1`) |
| `duplicate_of_id` | `UUID` | `NULL` | Parent feedback item ID |
| `audio_storage_path` | `TEXT` | `NULL` | Private Supabase Storage path for `call_transcript` |
| `processing_status` | `processing_status_enum` | `NOT NULL DEFAULT 'pending'` | |
| `vector_sync_status` | `vector_sync_status_enum` | `NOT NULL DEFAULT 'pending'` | |
| `taxonomy_version_id` | `UUID` | `NULL` | Version used to classify this record |
| `search_tsv` | `TSVECTOR` | `GENERATED ALWAYS AS (to_tsvector('english', COALESCE(normalized_text, ''))) STORED` | Native PostgreSQL full-text index |
| `source_created_at` | `TIMESTAMPTZ` | `NOT NULL` | Event timestamp from channel |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | Partition key (usually aligned to `source_created_at` month for pruning, or ingestion time — **Design Decision:** Partition by `source_created_at` aliased as `created_at` / partition key `created_at = source_created_at` with separate `ingested_at TIMESTAMPTZ NOT NULL DEFAULT NOW()` so date-range CX queries prune partitions directly!) |
| `ingested_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | Platform receipt timestamp |

- **Partitioning & Indexes:**
  - `PARTITION BY RANGE (created_at)` (1 partition per calendar month, e.g., `feedback_items_2026_12`).
  - `PRIMARY KEY (id, created_at)`
  - `UNIQUE INDEX idx_feedback_dedup (organization_id, data_source_id, content_hash, created_at)`
  - `INDEX idx_feedback_org_time (organization_id, created_at DESC) WHERE is_duplicate = FALSE`
  - `INDEX idx_feedback_org_source_type (organization_id, data_source_id, data_type, created_at DESC) WHERE is_duplicate = FALSE`
  - `INDEX idx_feedback_author_gdpr (organization_id, author_external_id)` & `INDEX idx_feedback_email_gdpr (organization_id, author_email_hash)`
  - `GIN INDEX idx_feedback_search_tsv (search_tsv)`
  - `GIN INDEX idx_feedback_trgm (normalized_text gin_trgm_ops)`
  - `BRIN INDEX idx_feedback_created_brin (created_at)`
  - `INDEX idx_feedback_vector_pending (organization_id, vector_sync_status) WHERE vector_sync_status <> 'synced'`

#### 22. `feedback_translations`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `feedback_id` | `UUID` | `NOT NULL` | |
| `feedback_created_at` | `TIMESTAMPTZ` | `NOT NULL` | |
| `source_language` | `TEXT` | `NOT NULL` | ISO code |
| `target_language` | `TEXT` | `NOT NULL DEFAULT 'en'` | |
| `original_text` | `TEXT` | `NOT NULL` | Post-PII-redacted source text |
| `translated_text` | `TEXT` | `NOT NULL` | English translation |
| `translator_model` | `TEXT` | `NOT NULL` | Model version identifier |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints:** `FOREIGN KEY (feedback_id, feedback_created_at) REFERENCES feedback_items(id, created_at) ON DELETE CASCADE`, `UNIQUE (feedback_id, feedback_created_at, target_language)`.

#### 23. `feedback_pii_redactions`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `feedback_id` | `UUID` | `NOT NULL` | |
| `feedback_created_at` | `TIMESTAMPTZ` | `NOT NULL` | |
| `entity_type` | `TEXT` | `NOT NULL` | e.g., `EMAIL_ADDRESS`, `PERSON`, `PHONE_NUMBER`, `CREDIT_CARD`, `US_SSN` |
| `placeholder_token` | `TEXT` | `NOT NULL` | e.g., `[REDACTED_EMAIL_1]` |
| `char_start` | `INTEGER` | `NOT NULL` | Offset in original pre-redacted text |
| `char_end` | `INTEGER` | `NOT NULL` | |
| `encrypted_original_value` | `BYTEA` | `NULL` | `NULL` in irreversible mode; `pgsodium` AEAD ciphertext in Enterprise `reversible_vault` mode |
| `vault_key_id` | `UUID` | `NULL` | Key reference in Supabase Vault |
| `confidence` | `REAL` | `NOT NULL` | Presidio confidence score |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints:** `FOREIGN KEY (feedback_id, feedback_created_at) REFERENCES feedback_items(id, created_at) ON DELETE CASCADE`, `INDEX idx_pii_feedback (organization_id, feedback_id)`.

#### 24. `feedback_attributes`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `feedback_id` | `UUID` | `NOT NULL` | |
| `feedback_created_at` | `TIMESTAMPTZ` | `NOT NULL` | |
| `attributes` | `JSONB` | `NOT NULL DEFAULT '{}'::jsonb` | Arbitrary CRM/transactional KV pairs (`country`, `plan_tier`, `arr`, `app_version`, `order_value`) |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints & Indexes:** `PRIMARY KEY (feedback_id, feedback_created_at)`, `FOREIGN KEY (feedback_id, feedback_created_at) REFERENCES feedback_items(id, created_at) ON DELETE CASCADE`, `GIN INDEX idx_feedback_attr_jsonb (attributes jsonb_path_ops)`, `INDEX idx_feedback_attr_org (organization_id, feedback_created_at DESC)`.

#### 25. `attribute_definitions`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `attribute_key` | `TEXT` | `NOT NULL` | JSONB key name |
| `display_name` | `TEXT` | `NOT NULL` | Friendly UI label |
| `value_type` | `TEXT` | `NOT NULL CHECK (value_type IN ('string','number','boolean','date','enum'))` | |
| `known_values` | `TEXT[]` | `NULL` | Top distinct facet values for UI dropdown autocomplete |
| `is_pii_sensitive` | `BOOLEAN` | `NOT NULL DEFAULT FALSE` | Masked in external share links |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints:** `UNIQUE (organization_id, attribute_key)`.

---

### Domain D: Lyra AI Intelligence & Governance (10 Tables)

#### 26. `taxonomy_versions`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NULL REFERENCES organizations(id) ON DELETE CASCADE` | `NULL` = global Universal Taxonomy |
| `version_tag` | `TEXT` | `NOT NULL` | e.g., `universal-v2.1`, `bespoke-v4` |
| `is_universal` | `BOOLEAN` | `NOT NULL DEFAULT FALSE` | TRUE for Free tier shared read-only model |
| `is_active` | `BOOLEAN` | `NOT NULL DEFAULT TRUE` | |
| `embedding_model` | `TEXT` | `NOT NULL DEFAULT 'BAAI/bge-m3'` | Pinned embedding model |
| `absa_model_identifier` | `TEXT` | `NOT NULL` | Pinned classifier/LLM version |
| `override_rate_30d` | `REAL` | `NULL` | Human-in-the-loop drift KPI (`F-10.5`) |
| `created_by` | `UUID` | `NULL REFERENCES users(id) ON DELETE SET NULL` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

#### 27. `categories`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NULL REFERENCES organizations(id) ON DELETE CASCADE` | `NULL` for Universal Taxonomy |
| `taxonomy_version_id` | `UUID` | `NOT NULL REFERENCES taxonomy_versions(id) ON DELETE CASCADE` | |
| `name` | `TEXT` | `NOT NULL` | Top-level Category (e.g., `"Delivery & Fulfillment"`) |
| `description` | `TEXT` | `NULL` | |
| `display_order` | `SMALLINT` | `NOT NULL DEFAULT 0` | |
| `archived_at` | `TIMESTAMPTZ` | `NULL` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints:** `UNIQUE (taxonomy_version_id, name) WHERE archived_at IS NULL`.

#### 28. `themes`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `taxonomy_version_id` | `UUID` | `NOT NULL REFERENCES taxonomy_versions(id) ON DELETE CASCADE` | |
| `category_id` | `UUID` | `NOT NULL REFERENCES categories(id) ON DELETE CASCADE` | |
| `name` | `TEXT` | `NOT NULL` | e.g., `"Shipping Speed"`, `"App Crashes"` |
| `description` | `TEXT` | `NOT NULL` | Semantic definition injected into ABSA classifier |
| `is_custom` | `BOOLEAN` | `NOT NULL DEFAULT FALSE` | TRUE for Enterprise admin-created themes |
| `is_feature_request_theme` | `BOOLEAN` | `NOT NULL DEFAULT FALSE` | Signals quarterly `feature_requests` Story pipeline |
| `archived_at` | `TIMESTAMPTZ` | `NULL` | |
| `created_by` | `UUID` | `NULL REFERENCES users(id) ON DELETE SET NULL` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints:** `UNIQUE (taxonomy_version_id, category_id, name) WHERE archived_at IS NULL`, `INDEX idx_themes_org_active (organization_id, taxonomy_version_id) WHERE archived_at IS NULL`.

#### 29. `theme_rules`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `theme_id` | `UUID` | `NOT NULL REFERENCES themes(id) ON DELETE CASCADE` | |
| `rule_type` | `TEXT` | `NOT NULL CHECK (rule_type IN ('boolean_query','semantic_examples','regex_exclude'))` | |
| `boolean_expression` | `TEXT` | `NULL` | e.g., `("apple pay" OR "google pay") AND NOT "gift card"` |
| `positive_examples` | `TEXT[]` | `NOT NULL DEFAULT '{}'` | Few-shot semantic anchor phrases |
| `negative_examples` | `TEXT[]` | `NOT NULL DEFAULT '{}'` | Boundary disambiguation examples |
| `min_similarity_threshold` | `REAL` | `NOT NULL DEFAULT 0.72 CHECK (min_similarity_threshold BETWEEN 0.30 AND 0.99)` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

#### 30. `feedback_theme_mentions`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `feedback_id` | `UUID` | `NOT NULL` | |
| `feedback_created_at` | `TIMESTAMPTZ` | `NOT NULL` | Denormalized for fast time-range scans |
| `theme_id` | `UUID` | `NOT NULL REFERENCES themes(id) ON DELETE CASCADE` | |
| `taxonomy_version_id` | `UUID` | `NOT NULL REFERENCES taxonomy_versions(id)` | |
| `sentiment` | `sentiment_enum` | `NOT NULL` | Aspect-level polarity (`positive`, `neutral`, `negative`) |
| `sentiment_score` | `REAL` | `NOT NULL CHECK (sentiment_score BETWEEN -1.0 AND 1.0)` | Continuous intensity |
| `confidence` | `REAL` | `NOT NULL CHECK (confidence BETWEEN 0.0 AND 1.0)` | Calibrated classifier probability |
| `assignment_source` | `TEXT` | `NOT NULL DEFAULT 'lyra_ai' CHECK (assignment_source IN ('lyra_ai','custom_rule','human_override'))` | Governance telemetry |
| `model_identifier` | `TEXT` | `NOT NULL` | |
| `prompt_version_id` | `UUID` | `NULL` | FK to `ai_model_prompts` |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints & Indexes:**
  - `FOREIGN KEY (feedback_id, feedback_created_at) REFERENCES feedback_items(id, created_at) ON DELETE CASCADE`
  - `UNIQUE (feedback_id, feedback_created_at, theme_id)` (1 canonical aspect sentiment per theme per feedback item)
  - `INDEX idx_ftm_org_theme_time (organization_id, theme_id, feedback_created_at DESC) INCLUDE (sentiment, confidence)`
  - `INDEX idx_ftm_org_time_sent (organization_id, feedback_created_at DESC, sentiment)`

#### 31. `observations`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `title` | `TEXT` | `NOT NULL` | Concise issue/praise headline |
| `summary` | `TEXT` | `NOT NULL` | Grounded synthesis of clustered snippets |
| `observation_type` | `observation_type_enum` | `NOT NULL` | `'issue'` or `'praise'` |
| `status` | `observation_status_enum` | `NOT NULL DEFAULT 'active'` | `'active'|'merged'|'archived'` |
| `merged_into_observation_id` | `UUID` | `NULL REFERENCES observations(id) ON DELETE SET NULL` | Pointer if merged (`F-04.6`) |
| `is_manually_curated` | `BOOLEAN` | `NOT NULL DEFAULT FALSE` | Protects human title/summary from auto-overwrite |
| `snippet_count` | `INTEGER` | `NOT NULL DEFAULT 0 CHECK (snippet_count >= 0)` | Maintained transactionally |
| `first_seen_at` | `TIMESTAMPTZ` | `NOT NULL` | Earliest linked snippet timestamp |
| `last_seen_at` | `TIMESTAMPTZ` | `NOT NULL` | Latest linked snippet timestamp |
| `trend_wow_pct` | `REAL` | `NULL` | Cached WoW velocity percentage |
| `external_ticket_urls` | `JSONB` | `NOT NULL DEFAULT '[]'::jsonb` | Linked Jira/Linear ticket metadata |
| `vector_sync_status` | `vector_sync_status_enum` | `NOT NULL DEFAULT 'pending'` | Centroid sync to `org_{hex}_observations` |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Indexes:** `INDEX idx_obs_org_status_vol (organization_id, status, snippet_count DESC)`, `INDEX idx_obs_org_last_seen (organization_id, last_seen_at DESC) WHERE status = 'active'`.

#### 32. `observation_themes` *(Enforces `>= 1` Linked Theme Invariant)*
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `observation_id` | `UUID` | `NOT NULL REFERENCES observations(id) ON DELETE CASCADE` | |
| `theme_id` | `UUID` | `NOT NULL REFERENCES themes(id) ON DELETE CASCADE` | |
| `is_primary` | `BOOLEAN` | `NOT NULL DEFAULT FALSE` | |
| `linked_by` | `UUID` | `NULL REFERENCES users(id) ON DELETE SET NULL` | NULL = auto-linked by Lyra AI |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints & Trigger:**
  - `PRIMARY KEY (observation_id, theme_id)`
  - `INDEX idx_obs_themes_theme (organization_id, theme_id)`
  - **PostgreSQL Invariant Trigger (`enforce_observation_min_one_theme`):**
    ```sql
    CREATE OR REPLACE FUNCTION check_observation_min_one_theme()
    RETURNS TRIGGER AS $$
    DECLARE
        obs_status observation_status_enum;
        remaining_count INTEGER;
    BEGIN
        SELECT status INTO obs_status FROM observations WHERE id = OLD.observation_id;
        -- Allow deletion if parent observation is being archived/merged/deleted
        IF obs_status IS NULL OR obs_status <> 'active' THEN
            RETURN OLD;
        END IF;
        SELECT COUNT(*) INTO remaining_count
        FROM observation_themes
        WHERE observation_id = OLD.observation_id AND theme_id <> OLD.theme_id;
        IF remaining_count < 1 THEN
            RAISE EXCEPTION 'OBSERVATION_MIN_ONE_THEME_REQUIRED: Active observation % must remain linked to at least 1 theme', OLD.observation_id
                USING ERRCODE = 'check_violation';
        END IF;
        RETURN OLD;
    END;
    $$ LANGUAGE plpgsql;

    CREATE TRIGGER trg_observation_themes_min_one
    BEFORE DELETE ON observation_themes
    FOR EACH ROW EXECUTE FUNCTION check_observation_min_one_theme();
    ```

#### 33. `observation_snippets`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | Canonical Quote Citation ID verified by Lyra Agent |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `observation_id` | `UUID` | `NOT NULL REFERENCES observations(id) ON DELETE CASCADE` | |
| `feedback_id` | `UUID` | `NOT NULL` | |
| `feedback_created_at` | `TIMESTAMPTZ` | `NOT NULL` | |
| `snippet_text` | `TEXT` | `NOT NULL` | Exact verbatim substring of `feedback_items.normalized_text` |
| `char_start` | `INTEGER` | `NOT NULL CHECK (char_start >= 0)` | Inclusive start offset for UI bold highlighting |
| `char_end` | `INTEGER` | `NOT NULL CHECK (char_end > char_start)` | Exclusive end offset |
| `original_char_start` | `INTEGER` | `NULL` | Aligned offset in `original_text` |
| `original_char_end` | `INTEGER` | `NULL` | |
| `sentiment` | `sentiment_enum` | `NOT NULL` | |
| `similarity_to_centroid` | `REAL` | `NOT NULL CHECK (similarity_to_centroid BETWEEN -1.0 AND 1.0)` | Clustering affinity score |
| `removed_at` | `TIMESTAMPTZ` | `NULL` | Set on human Snippet removal (`F-04.6`) |
| `removed_by` | `UUID` | `NULL REFERENCES users(id) ON DELETE SET NULL` | |
| `do_not_reassign` | `BOOLEAN` | `NOT NULL DEFAULT FALSE` | **Strict Invariant:** Prevents clustering workers from auto-reassigning removed snippet |
| `vector_sync_status` | `vector_sync_status_enum` | `NOT NULL DEFAULT 'pending'` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints & Indexes:**
  - `FOREIGN KEY (feedback_id, feedback_created_at) REFERENCES feedback_items(id, created_at) ON DELETE CASCADE`
  - `INDEX idx_snippets_obs_active (organization_id, observation_id, feedback_created_at DESC) WHERE removed_at IS NULL`
  - `INDEX idx_snippets_feedback (organization_id, feedback_id, feedback_created_at)`
  - `UNIQUE INDEX idx_snippets_no_dup_active (observation_id, feedback_id, char_start, char_end) WHERE removed_at IS NULL`

#### 34. `observation_merge_history`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `target_observation_id` | `UUID` | `NOT NULL REFERENCES observations(id) ON DELETE CASCADE` | Surviving Observation |
| `source_observation_ids` | `UUID[]` | `NOT NULL` | Merged-and-archived source IDs |
| `source_snapshots` | `JSONB` | `NOT NULL` | Titles, summaries, theme IDs before merge |
| `snippets_moved_count` | `INTEGER` | `NOT NULL` | |
| `merged_by` | `UUID` | `NULL REFERENCES users(id) ON DELETE SET NULL` | |
| `merged_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

#### 35. `ai_model_prompts`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NULL REFERENCES organizations(id) ON DELETE CASCADE` | `NULL` = global platform prompt |
| `prompt_key` | `TEXT` | `NOT NULL` | e.g., `absa_classifier`, `snippet_extractor`, `story_top_issues`, `lyra_agent_synthesizer` |
| `version` | `INTEGER` | `NOT NULL` | Monotonic prompt revision |
| `model_identifier` | `TEXT` | `NOT NULL` | Target LLM identifier |
| `template_hash` | `TEXT` | `NOT NULL` | SHA-256 of prompt template for ISO 42001 audit |
| `is_active` | `BOOLEAN` | `NOT NULL DEFAULT TRUE` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints:** `UNIQUE NULLS NOT DISTINCT (organization_id, prompt_key, version)`.

---

### Domain E: Analytics, Pre-Aggregated Rollups & Anomalies (4 Tables)

#### 36. `daily_metric_rollups`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `bucket_date` | `DATE` | `NOT NULL` | UTC day bucket |
| `data_source_id` | `UUID` | `NOT NULL REFERENCES data_sources(id) ON DELETE CASCADE` | |
| `data_type` | `data_type_enum` | `NOT NULL` | |
| `response_count` | `INTEGER` | `NOT NULL DEFAULT 0` | Non-duplicate items |
| `with_text_count` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `promoter_count` | `INTEGER` | `NOT NULL DEFAULT 0` | NPS `score >= 9` |
| `passive_count` | `INTEGER` | `NOT NULL DEFAULT 0` | NPS `7 <= score <= 8` |
| `detractor_count` | `INTEGER` | `NOT NULL DEFAULT 0` | NPS `score <= 6` |
| `csat_satisfied_count` | `INTEGER` | `NOT NULL DEFAULT 0` | Top-2-box satisfied |
| `ces_favorable_count` | `INTEGER` | `NOT NULL DEFAULT 0` | Low-effort favorable |
| `score_sum` | `NUMERIC(14,4)` | `NOT NULL DEFAULT 0` | Additive sum for Average Score |
| `score_count` | `INTEGER` | `NOT NULL DEFAULT 0` | Non-null score count |
| `pos_mention_count` | `INTEGER` | `NOT NULL DEFAULT 0` | Positive `feedback_theme_mentions` |
| `neu_mention_count` | `INTEGER` | `NOT NULL DEFAULT 0` | Neutral `feedback_theme_mentions` |
| `neg_mention_count` | `INTEGER` | `NOT NULL DEFAULT 0` | Negative `feedback_theme_mentions` |
| `unthemed_promoter_count` | `INTEGER` | `NOT NULL DEFAULT 0` | For exact 200-pt NPS residual conservation |
| `unthemed_detractor_count` | `INTEGER` | `NOT NULL DEFAULT 0` | For exact 200-pt NPS residual conservation |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints & Indexes:** `PRIMARY KEY (organization_id, bucket_date, data_source_id, data_type)`, `INDEX idx_dmr_org_date (organization_id, bucket_date DESC)`.

#### 37. `daily_theme_rollups`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `bucket_date` | `DATE` | `NOT NULL` | |
| `data_source_id` | `UUID` | `NOT NULL REFERENCES data_sources(id) ON DELETE CASCADE` | |
| `data_type` | `data_type_enum` | `NOT NULL` | |
| `theme_id` | `UUID` | `NOT NULL REFERENCES themes(id) ON DELETE CASCADE` | |
| `pos_mention_count` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `neu_mention_count` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `neg_mention_count` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `nps_pos_weight_sum` | `NUMERIC(16,6)` | `NOT NULL DEFAULT 0` | Sum of `1 / k_i_eff` across Promoters citing theme (`200 * sum / N = I_t+`) |
| `nps_neg_weight_sum` | `NUMERIC(16,6)` | `NOT NULL DEFAULT 0` | Sum of `1 / k_i_eff` across Detractors citing theme (`-200 * sum / N = I_t-`) |
| `score_gain_weight_sum` | `NUMERIC(16,6)` | `NOT NULL DEFAULT 0` | Additive Average Score gained-point weight |
| `score_loss_weight_sum` | `NUMERIC(16,6)` | `NOT NULL DEFAULT 0` | Additive Average Score lost-point weight |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints & Indexes:** `PRIMARY KEY (organization_id, bucket_date, data_source_id, data_type, theme_id)`, `INDEX idx_dtr_org_theme_date (organization_id, theme_id, bucket_date DESC)`.

#### 38. `impact_analysis_cache`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `cache_key` | `TEXT` | `NOT NULL` | SHA-256 of `(metric, filter_dsl, compare_range, allowed_spaces)` |
| `org_data_watermark` | `BIGINT` | `NOT NULL` | Invalidates automatically when org data changes |
| `payload` | `JSONB` | `NOT NULL` | Pre-computed Impact Analysis response |
| `expires_at` | `TIMESTAMPTZ` | `NOT NULL` | Default +15 min TTL |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints:** `UNIQUE (organization_id, cache_key)`.

#### 39. `anomalies`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `space_id` | `UUID` | `NULL REFERENCES spaces(id) ON DELETE CASCADE` | |
| `anomaly_type` | `TEXT` | `NOT NULL CHECK (anomaly_type IN ('theme_volume_spike','theme_negativity_spike','metric_drop'))` | |
| `metric_name` | `TEXT` | `NOT NULL` | e.g., `'nps'`, `'net_sentiment'`, `'theme_negative_volume'` |
| `theme_id` | `UUID` | `NULL REFERENCES themes(id) ON DELETE CASCADE` | |
| `severity` | `anomaly_severity_enum` | `NOT NULL` | `'low'|'medium'|'high'|'critical'` |
| `observed_value` | `NUMERIC(12,4)` | `NOT NULL` | |
| `expected_baseline` | `NUMERIC(12,4)` | `NOT NULL` | Seasonal + EWMA expected value |
| `z_score` | `REAL` | `NOT NULL` | Modified Z-score |
| `sample_size` | `INTEGER` | `NOT NULL` | Must satisfy `>= 15` volume guard |
| `window_start` | `TIMESTAMPTZ` | `NOT NULL` | |
| `window_end` | `TIMESTAMPTZ` | `NOT NULL` | |
| `status` | `TEXT` | `NOT NULL DEFAULT 'open' CHECK (status IN ('open','acknowledged','dismissed','resolved'))` | |
| `acknowledged_by` | `UUID` | `NULL REFERENCES users(id) ON DELETE SET NULL` | |
| `external_ticket_url` | `TEXT` | `NULL` | Linked Jira/Linear issue |
| `detected_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Indexes:** `INDEX idx_anomalies_org_status_time (organization_id, status, detected_at DESC)`.

---

### Domain F: Agentic CX Layer & MCP (6 Tables)

#### 40. `proactive_stories`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `space_id` | `UUID` | `NOT NULL REFERENCES spaces(id) ON DELETE CASCADE` | |
| `story_type` | `story_type_enum` | `NOT NULL` | `'top_issues'|'top_praises'|'growing_issues'|'feature_requests'` |
| `period_start` | `DATE` | `NOT NULL` | Mon (weekly) or Quarter day 1 (quarterly) |
| `period_end` | `DATE` | `NOT NULL` | Sun (weekly) or Quarter last day |
| `headline` | `TEXT` | `NOT NULL` | |
| `executive_summary` | `TEXT` | `NOT NULL` | Grounded 2–4 sentence synthesis |
| `metrics_payload` | `JSONB` | `NOT NULL` | Quantified KPIs & ECharts chart specifications |
| `cited_snippet_ids` | `UUID[]` | `NOT NULL` | Verified `observation_snippets.id` array |
| `model_identifier` | `TEXT` | `NOT NULL` | |
| `prompt_version_id` | `UUID` | `NULL REFERENCES ai_model_prompts(id)` | |
| `is_pinned` | `BOOLEAN` | `NOT NULL DEFAULT FALSE` | |
| `published_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints:** `UNIQUE (space_id, story_type, period_start, period_end)`, `INDEX idx_stories_org_space_pub (organization_id, space_id, published_at DESC)`.

#### 41. `story_observations`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `story_id` | `UUID` | `NOT NULL REFERENCES proactive_stories(id) ON DELETE CASCADE` | |
| `observation_id` | `UUID` | `NOT NULL REFERENCES observations(id) ON DELETE CASCADE` | |
| `rank_order` | `SMALLINT` | `NOT NULL` | 1..7 |
| `period_volume` | `INTEGER` | `NOT NULL` | |
| `prior_period_volume` | `INTEGER` | `NOT NULL` | |
| `delta_pct` | `REAL` | `NULL` | |
| `impact_points` | `REAL` | `NULL` | |

- **Constraints:** `PRIMARY KEY (story_id, observation_id)`.

#### 42. `lyra_conversations`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `user_id` | `UUID` | `NOT NULL REFERENCES users(id) ON DELETE CASCADE` | |
| `space_id` | `UUID` | `NULL REFERENCES spaces(id) ON DELETE SET NULL` | Active Space context |
| `title` | `TEXT` | `NOT NULL DEFAULT 'New Analysis'` | Auto-titled after 1st turn |
| `origin_channel` | `TEXT` | `NOT NULL DEFAULT 'web' CHECK (origin_channel IN ('web','slack','teams'))` | |
| `context_filter_dsl` | `JSONB` | `NOT NULL DEFAULT '{}'::jsonb` | Initialized filter scope (e.g., from Story handoff) |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Indexes:** `INDEX idx_lyra_conv_org_user (organization_id, user_id, updated_at DESC)`.

#### 43. `lyra_messages`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `conversation_id` | `UUID` | `NOT NULL REFERENCES lyra_conversations(id) ON DELETE CASCADE` | |
| `role` | `TEXT` | `NOT NULL CHECK (role IN ('user','assistant','tool'))` | |
| `content` | `TEXT` | `NOT NULL` | Markdown response with `[Q1]` / `[M1]` citation tokens |
| `tool_calls` | `JSONB` | `NULL` | Deterministic SQL/Analytics/Vector tool invocations & outputs |
| `verified_citations` | `JSONB` | `NOT NULL DEFAULT '[]'::jsonb` | Verified `snippet_id`, `feedback_id`, exact quote, metric proof |
| `follow_up_suggestions` | `TEXT[]` | `NOT NULL DEFAULT '{}'` | 3 contextual next questions |
| `model_identifier` | `TEXT` | `NULL` | |
| `prompt_version_id` | `UUID` | `NULL REFERENCES ai_model_prompts(id)` | |
| `tokens_input` | `INTEGER` | `NULL` | |
| `tokens_output` | `INTEGER` | `NULL` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Indexes:** `INDEX idx_lyra_msg_conv (conversation_id, created_at ASC)`.

#### 44. `lyra_artifacts`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `conversation_id` | `UUID` | `NOT NULL REFERENCES lyra_conversations(id) ON DELETE CASCADE` | |
| `message_id` | `UUID` | `NOT NULL REFERENCES lyra_messages(id) ON DELETE CASCADE` | |
| `artifact_type` | `TEXT` | `NOT NULL CHECK (artifact_type IN ('chart_spec','impact_table','executive_brief','observation_comparison'))` | |
| `title` | `TEXT` | `NOT NULL` | |
| `spec_payload` | `JSONB` | `NOT NULL` | Structured ECharts / table / brief JSON |
| `created_by` | `UUID` | `NOT NULL REFERENCES users(id) ON DELETE CASCADE` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

#### 45. `mcp_audit_logs`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `api_key_id` | `UUID` | `NULL REFERENCES api_keys(id) ON DELETE SET NULL` | |
| `oauth_subject_user_id` | `UUID` | `NULL REFERENCES users(id) ON DELETE SET NULL` | |
| `client_name` | `TEXT` | `NULL` | e.g., `'claude-desktop'`, `'chatgpt-enterprise'` |
| `tool_name` | `TEXT` | `NOT NULL` | One of the 7 canonical MCP tools |
| `required_scope` | `TEXT` | `NOT NULL CHECK (required_scope IN ('mcp_read','mcp_act'))` | |
| `request_params` | `JSONB` | `NOT NULL` | Sanitized tool arguments |
| `response_row_count` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `status` | `TEXT` | `NOT NULL CHECK (status IN ('success','denied','error'))` | |
| `error_code` | `TEXT` | `NULL` | |
| `latency_ms` | `INTEGER` | `NOT NULL` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Indexes:** `INDEX idx_mcp_audit_org_time (organization_id, created_at DESC)`.

---

### Domain G: BI, Reporting, Sharing, Exports, Workflows & Rate Limiting (9 Tables)

#### 46. `reports`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `space_id` | `UUID` | `NULL REFERENCES spaces(id) ON DELETE SET NULL` | |
| `name` | `TEXT` | `NOT NULL` | |
| `description` | `TEXT` | `NULL` | |
| `chart_type` | `TEXT` | `NOT NULL CHECK (chart_type IN ('line_trend','area_trend','stacked_bar','grouped_bar','diverging_impact','kpi_scorecard','sentiment_distribution','theme_table','observation_table'))` | |
| `metric_config` | `JSONB` | `NOT NULL` | Metric name, breakdown dimension, granularity, PoP mode |
| `filter_dsl` | `JSONB` | `NOT NULL DEFAULT '{}'::jsonb` | |
| `created_by` | `UUID` | `NULL REFERENCES users(id) ON DELETE SET NULL` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

#### 47. `dashboards`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `space_id` | `UUID` | `NULL REFERENCES spaces(id) ON DELETE SET NULL` | |
| `name` | `TEXT` | `NOT NULL` | |
| `description` | `TEXT` | `NULL` | |
| `visibility` | `TEXT` | `NOT NULL DEFAULT 'organization' CHECK (visibility IN ('private','space_members','organization'))` | |
| `default_filter_dsl` | `JSONB` | `NOT NULL DEFAULT '{}'::jsonb` | Global dashboard override defaults |
| `created_by` | `UUID` | `NULL REFERENCES users(id) ON DELETE SET NULL` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

#### 48. `dashboard_widgets`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `dashboard_id` | `UUID` | `NOT NULL REFERENCES dashboards(id) ON DELETE CASCADE` | |
| `report_id` | `UUID` | `NULL REFERENCES reports(id) ON DELETE CASCADE` | |
| `artifact_id` | `UUID` | `NULL REFERENCES lyra_artifacts(id) ON DELETE CASCADE` | Supports pinning Lyra artifacts |
| `title_override` | `TEXT` | `NULL` | |
| `grid_x` | `SMALLINT` | `NOT NULL CHECK (grid_x BETWEEN 0 AND 11)` | 12-col layout |
| `grid_y` | `SMALLINT` | `NOT NULL CHECK (grid_y >= 0)` | |
| `grid_w` | `SMALLINT` | `NOT NULL CHECK (grid_w BETWEEN 1 AND 12)` | |
| `grid_h` | `SMALLINT` | `NOT NULL CHECK (grid_h >= 1)` | |
| `ignore_global_filters` | `BOOLEAN` | `NOT NULL DEFAULT FALSE` | Pin widget filter |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints:** `CHECK ((report_id IS NOT NULL)::int + (artifact_id IS NOT NULL)::int = 1)`.

#### 49. `share_links`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `resource_type` | `TEXT` | `NOT NULL CHECK (resource_type IN ('report','dashboard','lyra_artifact'))` | |
| `resource_id` | `UUID` | `NOT NULL` | |
| `token_hash` | `TEXT` | `NOT NULL UNIQUE` | SHA-256 of 256-bit random share token |
| `passcode_hash` | `TEXT` | `NULL` | Optional bcrypt passcode |
| `expires_at` | `TIMESTAMPTZ` | `NULL` | |
| `revoked_at` | `TIMESTAMPTZ` | `NULL` | |
| `created_by` | `UUID` | `NULL REFERENCES users(id) ON DELETE SET NULL` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

#### 50. `export_jobs`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `requested_by` | `UUID` | `NOT NULL REFERENCES users(id) ON DELETE CASCADE` | |
| `export_format` | `TEXT` | `NOT NULL CHECK (export_format IN ('csv','pdf'))` | |
| `target_type` | `TEXT` | `NOT NULL CHECK (target_type IN ('feedback_query','report','dashboard','story','lyra_artifact'))` | |
| `target_config` | `JSONB` | `NOT NULL` | Filter DSL or resource UUID |
| `status` | `TEXT` | `NOT NULL DEFAULT 'queued' CHECK (status IN ('queued','processing','completed','failed'))` | |
| `row_count` | `INTEGER` | `NULL` | |
| `storage_path` | `TEXT` | `NULL` | Private Supabase Storage path (`exports/{org_id}/{id}.{ext}`) |
| `error_message` | `TEXT` | `NULL` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |
| `completed_at` | `TIMESTAMPTZ` | `NULL` | |

#### 51. `workflows`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `space_id` | `UUID` | `NULL REFERENCES spaces(id) ON DELETE SET NULL` | |
| `name` | `TEXT` | `NOT NULL` | |
| `trigger_type` | `TEXT` | `NOT NULL CHECK (trigger_type IN ('scheduled_digest','anomaly_detected','metric_threshold','theme_volume_threshold'))` | |
| `trigger_config` | `JSONB` | `NOT NULL` | Cron expr / severity / metric threshold / cooldown_minutes |
| `action_type` | `TEXT` | `NOT NULL CHECK (action_type IN ('email','slack','teams','jira','linear','outbound_webhook'))` | |
| `action_config` | `JSONB` | `NOT NULL` | Channel IDs, recipient emails, Jira project key, webhook URL |
| `vault_secret_id` | `UUID` | `NULL` | Encrypted Slack/Jira/Linear token or outbound signing secret |
| `is_enabled` | `BOOLEAN` | `NOT NULL DEFAULT TRUE` | |
| `next_run_at` | `TIMESTAMPTZ` | `NULL` | For `scheduled_digest` |
| `last_triggered_at` | `TIMESTAMPTZ` | `NULL` | Enforces cooldown deduplication |
| `created_by` | `UUID` | `NULL REFERENCES users(id) ON DELETE SET NULL` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |
| `updated_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

#### 52. `workflow_runs`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `workflow_id` | `UUID` | `NOT NULL REFERENCES workflows(id) ON DELETE CASCADE` | |
| `trigger_event_id` | `UUID` | `NULL` | Anomaly ID or Story ID |
| `status` | `TEXT` | `NOT NULL CHECK (status IN ('running','succeeded','failed','skipped_cooldown'))` | |
| `http_status_code` | `SMALLINT` | `NULL` | External API response code |
| `response_summary` | `JSONB` | `NULL` | Created Jira key / Slack ts / error body |
| `started_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |
| `finished_at` | `TIMESTAMPTZ` | `NULL` | |

- **Indexes:** `INDEX idx_wf_runs_workflow (workflow_id, started_at DESC)`.

#### 53. `alert_subscriptions`
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `UUID` | `PRIMARY KEY DEFAULT gen_random_uuid()` | |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | |
| `user_id` | `UUID` | `NOT NULL REFERENCES users(id) ON DELETE CASCADE` | |
| `space_id` | `UUID` | `NULL REFERENCES spaces(id) ON DELETE CASCADE` | |
| `event_types` | `TEXT[]` | `NOT NULL` | e.g., `{'proactive_story','anomaly_high','quota_warning'}` |
| `channels` | `TEXT[]` | `NOT NULL DEFAULT '{in_app,email}'` | |
| `created_at` | `TIMESTAMPTZ` | `NOT NULL DEFAULT NOW()` | |

- **Constraints:** `UNIQUE NULLS NOT DISTINCT (organization_id, user_id, space_id)`.

#### 54. `rate_limit_counters` *(UNLOGGED Distributed Sliding-Window Counter)*
| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `bucket_key` | `TEXT` | `PRIMARY KEY` | Format `{org_id}:{scope}:{actor_hash}:{window_epoch_min}` |
| `organization_id` | `UUID` | `NOT NULL REFERENCES organizations(id) ON DELETE CASCADE` | Tenant isolation |
| `scope` | `TEXT` | `NOT NULL` | e.g., `'api_general'`, `'ingest'`, `'lyra_agent'`, `'mcp_act'`, `'exports'` |
| `request_count` | `INTEGER` | `NOT NULL DEFAULT 1 CHECK (request_count >= 0)` | Atomically incremented via `INSERT ... ON CONFLICT DO UPDATE` |
| `window_start` | `TIMESTAMPTZ` | `NOT NULL` | Start of current 60s / 3600s window |
| `expires_at` | `TIMESTAMPTZ` | `NOT NULL` | Purged every 15 minutes by `pg_cron` |

- **Storage & Indexes:** Created as `CREATE UNLOGGED TABLE rate_limit_counters` for zero WAL overhead; `INDEX idx_rate_limit_expires (expires_at)`.

---

## 4. Supabase Row-Level Security (RLS) Policies

Every table in the `public` schema enables `ENABLE ROW LEVEL SECURITY` and `FORCE ROW LEVEL SECURITY`. FastAPI executes queries via a dedicated `app_authenticated` PostgreSQL role after setting transaction-scoped session context:

```sql
-- Helper Functions for Deterministic RLS Context Resolution
CREATE OR REPLACE FUNCTION app_current_org_id() RETURNS UUID AS $$
    SELECT NULLIF(current_setting('app.current_org_id', true), '')::UUID;
$$ LANGUAGE SQL STABLE;

CREATE OR REPLACE FUNCTION app_current_user_id() RETURNS UUID AS $$
    SELECT COALESCE(
        NULLIF(current_setting('app.current_user_id', true), '')::UUID,
        auth.uid()
    );
$$ LANGUAGE SQL STABLE;

CREATE OR REPLACE FUNCTION app_has_permission(perm TEXT) RETURNS BOOLEAN AS $$
    SELECT EXISTS (
        SELECT 1
        FROM organization_members om
        JOIN role_permissions rp ON rp.role_id = om.role_id
        WHERE om.organization_id = app_current_org_id()
          AND om.user_id = app_current_user_id()
          AND om.status = 'active'
          AND rp.permission_slug = perm
    );
$$ LANGUAGE SQL STABLE SECURITY DEFINER;
```

### 4.1 Core Tenant Isolation Policy (Applied to All Tenant-Scoped Tables)
```sql
ALTER TABLE feedback_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE feedback_items FORCE ROW LEVEL SECURITY;

-- Tenant + Data Source ACL Read Policy
CREATE POLICY feedback_items_tenant_read ON feedback_items
FOR SELECT TO app_authenticated
USING (
    organization_id = app_current_org_id()
    AND (
        NULLIF(current_setting('app.allowed_source_ids', true), '') IS NULL
        OR data_source_id = ANY(string_to_array(current_setting('app.allowed_source_ids', true), ',')::UUID[])
    )
);

-- Tenant-Scoped Write Policy (Ingestion & Worker Role)
CREATE POLICY feedback_items_tenant_write ON feedback_items
FOR ALL TO app_worker
USING (organization_id = app_current_org_id())
WITH CHECK (organization_id = app_current_org_id());
```

### 4.2 Space-Scoped Visibility Policy (`spaces`, `proactive_stories`, `anomalies`)
```sql
ALTER TABLE proactive_stories ENABLE ROW LEVEL SECURITY;
ALTER TABLE proactive_stories FORCE ROW LEVEL SECURITY;

CREATE POLICY stories_space_isolation ON proactive_stories
FOR SELECT TO app_authenticated
USING (
    organization_id = app_current_org_id()
    AND (
        NOT EXISTS (
            SELECT 1 FROM organization_members om
            WHERE om.organization_id = app_current_org_id()
              AND om.user_id = app_current_user_id()
              AND om.restricted_to_assigned_spaces = TRUE
        )
        OR EXISTS (
            SELECT 1 FROM space_members sm
            WHERE sm.space_id = proactive_stories.space_id
              AND sm.user_id = app_current_user_id()
        )
    )
);
```

### 4.3 Reversible PII Vault Gate (`feedback_pii_redactions`)
```sql
ALTER TABLE feedback_pii_redactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE feedback_pii_redactions FORCE ROW LEVEL SECURITY;

-- Only users explicitly holding `view_pii` can read encrypted PII rows
CREATE POLICY pii_vault_read_gate ON feedback_pii_redactions
FOR SELECT TO app_authenticated
USING (
    organization_id = app_current_org_id()
    AND app_has_permission('view_pii')
);
```

### 4.4 Immutable Audit Log Enforcement (`audit_logs`, `mcp_audit_logs`)
```sql
ALTER TABLE audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE audit_logs FORCE ROW LEVEL SECURITY;

CREATE POLICY audit_logs_read ON audit_logs
FOR SELECT TO app_authenticated
USING (organization_id = app_current_org_id() AND app_has_permission('view_audit_logs'));

CREATE POLICY audit_logs_append_only ON audit_logs
FOR INSERT TO app_authenticated, app_worker
WITH CHECK (organization_id = app_current_org_id());

-- Zero UPDATE or DELETE policies defined for app_authenticated or app_worker -> PostgreSQL denies mutation unconditionally.
```

### 4.5 Universal vs. Bespoke Taxonomy Read Policy (`categories`, `themes`, `taxonomy_versions`)
```sql
CREATE POLICY themes_universal_or_tenant_read ON themes
FOR SELECT TO app_authenticated
USING (
    organization_id IS NULL  -- Shared read-only Universal Taxonomy
    OR organization_id = app_current_org_id()
);

CREATE POLICY themes_tenant_mutate ON themes
FOR ALL TO app_authenticated
USING (organization_id = app_current_org_id() AND app_has_permission('manage_themes'))
WITH CHECK (organization_id = app_current_org_id() AND app_has_permission('manage_themes'));
```

### 4.6 Service-Role & Worker Governance Rules
- `app_worker` (used by Python async worker containers) is **NOT** a `SUPERUSER` and does **NOT** hold `BYPASSRLS`. Every worker task MUST begin its transaction with `SET LOCAL app.current_org_id = $job_org_id` before reading or mutating any tenant table.
- Only the `supabase_admin` / migration role used for DDL migrations, `pg_cron` queue reaping, and partition creation has `BYPASSRLS`.

---

## 5. ChromaDB Vector Store Schema & Synchronization Protocol

### 5.1 Per-Tenant Physical Collection Layout
Each organization owns exactly 3 physically isolated ChromaDB collections (HNSW cosine space, `ef_construction = 200`, `M = 32`, `ef_search = 100`), routed across shards via `sha256(org_id) % N`:

| Collection Name Pattern | Vector Dim | Embedding Model | Vector ID Key | Primary Use Cases |
| :--- | :---: | :--- | :--- | :--- |
| `org_{org_id_hex}_snippets` | `1024` | `BAAI/bge-m3` (L2-norm) | `observation_snippets.id` (UUID str) | Fine-grained semantic snippet search, Lyra Agent grounded quote retrieval, Observation sub-cluster verification |
| `org_{org_id_hex}_feedback` | `1024` | `BAAI/bge-m3` (L2-norm) | `feedback_items.id` (UUID str) | Feedback Explorer Hybrid Semantic+FTS search (`F-07.2`), Fuzzy near-duplicate detection (`F-03.1`) |
| `org_{org_id_hex}_observations` | `1024` | `BAAI/bge-m3` (L2-norm) | `observations.id` (UUID str) | Fast nearest-Observation centroid lookup during streaming ingestion clustering (`F-04.4`) & Lyra Agent Observation discovery |

### 5.2 Exact Metadata Payload Schemas (ChromaDB Scalar-Safe Types)

#### Collection 1: `org_{org_id_hex}_snippets`
| Metadata Field | Type | Indexed Filter Example | Notes |
| :--- | :---: | :--- | :--- |
| `org_id` | `str` | `{"org_id": {"$eq": "<uuid>"}}` | Defense-in-depth assertion |
| `project_id` | `str` | `{"project_id": {"$eq": "<source_uuid>"}}` | Alias for `data_source_id` / project scoping |
| `source_id` | `str` | `{"source_id": {"$in": [...]}}` | Matches `feedback_items.data_source_id` |
| `data_type` | `str` | `{"data_type": {"$eq": "nps"}}` | Matches `data_type_enum` |
| `feedback_id` | `str` | `{"feedback_id": {"$eq": "<uuid>"}}` | Used for atomic GDPR `delete(where={"feedback_id": ...})` |
| `observation_id` | `str` | `{"observation_id": {"$eq": "<uuid>"}}` | Updated atomically on Observation Merge |
| `primary_theme_id` | `str` | `{"primary_theme_id": {"$in": [...]}}` | Primary linked Theme UUID |
| `theme_ids` | `str` | Pipe-delimited `\|uuid1\|uuid2\|` | Audit & secondary check |
| `space_ids` | `str` | Pipe-delimited `\|space1\|space2\|` | Plus boolean flags `sp_{short_id}: True` for fast ChromaDB `$eq` pre-filtering on Spaces |
| `sentiment` | `str` | `{"sentiment": {"$eq": "negative"}}` | `'positive' \| 'neutral' \| 'negative'` |
| `score` | `float` | `{"score": {"$lte": 6.0}}` | `-1.0` when `score IS NULL` |
| `created_at_ts` | `int` | `{"created_at_ts": {"$gte": 1767225600}}` | Unix epoch seconds for range pre-filtering |
| `taxonomy_version_id` | `str` | `{"taxonomy_version_id": {"$eq": "<uuid>"}}` | Governance pinning |

#### Collection 2: `org_{org_id_hex}_feedback`
- Metadata fields: `org_id`, `project_id`, `source_id`, `data_type`, `feedback_id`, `primary_theme_id`, `theme_ids`, `space_ids`, `sentiment`, `score`, `created_at_ts`, `author_external_id_hash`, `is_duplicate` (`bool`), `taxonomy_version_id`.

#### Collection 3: `org_{org_id_hex}_observations`
- Metadata fields: `org_id`, `observation_id`, `observation_type` (`'issue'|'praise'`), `status` (`'active'|'merged'|'archived'`), `primary_theme_id`, `theme_ids`, `snippet_count` (`int`), `last_seen_ts` (`int`).

### 5.3 Dual-Write Consistency & Reconciliation Job (`reconcile_vector_store`)
1. **Forward Write Path:**
   - NLP worker commits `feedback_items` and `observation_snippets` to PostgreSQL with `vector_sync_status = 'pending'`.
   - Worker immediately upserts embeddings + metadata to ChromaDB via `VectorStoreAdapter.upsert_vectors(...)`.
   - On HTTP 200 ACK from ChromaDB, worker updates `vector_sync_status = 'synced'` in PostgreSQL.
2. **Observation Merge Sync:**
   - When `observations` A merges into B, transaction commits in PostgreSQL and enqueues `reconcile_vector_store` with `target_observation_id = B`, which updates `observation_id` metadata on moved snippets in `org_{hex}_snippets`, recomputes B's centroid in `org_{hex}_observations`, and hard-deletes A from `org_{hex}_observations`.
3. **Nightly Self-Healing Reconciliation (`pg_cron` 02:00 UTC):**
   - Queries PostgreSQL for any rows where `vector_sync_status IN ('pending', 'failed') AND updated_at < NOW() - INTERVAL '10 minutes'` and retries upsert.
   - Compares active ID sets for tenants with `delete_pending` or GDPR erasures in the past 24h, purging any orphaned ChromaDB vector IDs.

### 5.4 GDPR Hard-Delete Synchronization Protocol (`F-10.3`)
Executed atomically inside `execute_gdpr_erasure` worker job:
1. Resolve all target `feedback_id`s (and their `observation_snippets.id`s and affected `observation_id`s + `bucket_date`s) in PostgreSQL for `(organization_id, subject_identifier)`.
2. Call `VectorStoreAdapter.delete_by_filter(org_id, "snippets", {"feedback_id": {"$in": target_feedback_ids}})`.
3. Call `VectorStoreAdapter.delete_by_ids(org_id, "feedback", target_feedback_ids)`.
4. Verify zero remaining matches in ChromaDB by running `get(where={"feedback_id": {"$in": target_feedback_ids}})` — must return `0` records before proceeding.
5. Delete associated audio/attachment objects from Supabase Storage (`audio-raw/{org_id}/...`).
6. Execute `DELETE FROM feedback_items WHERE organization_id = $1 AND id = ANY($2)` (cascading `feedback_translations`, `feedback_pii_redactions`, `feedback_attributes`, `feedback_theme_mentions`, `observation_snippets`).
7. Recalculate `observations.snippet_count` and ChromaDB centroids for affected `observation_id`s (archiving any Observation whose `snippet_count` drops to `0` and removing it from `org_{hex}_observations`).
8. Recompute affected `daily_metric_rollups` and `daily_theme_rollups` dates, bump `organizations.data_watermark`, and mark `gdpr_deletion_requests.status = 'completed'` with SHA-256 `verification_hash`.
