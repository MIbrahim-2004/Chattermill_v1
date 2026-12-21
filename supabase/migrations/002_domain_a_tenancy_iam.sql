-- 002_domain_a_tenancy_iam.sql
-- Domain A: Tenancy, Billing & IAM (14 Tables)

-- 1. organizations
CREATE TABLE IF NOT EXISTS public.organizations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name TEXT NOT NULL,
    slug TEXT NOT NULL UNIQUE,
    default_timezone TEXT NOT NULL DEFAULT 'UTC',
    require_mfa BOOLEAN NOT NULL DEFAULT FALSE,
    sso_enabled BOOLEAN NOT NULL DEFAULT FALSE,
    sso_provider_id TEXT NULL,
    verified_domains TEXT[] NOT NULL DEFAULT '{}',
    pii_mode TEXT NOT NULL DEFAULT 'irreversible_mask'
        CHECK (pii_mode IN ('irreversible_mask', 'reversible_vault')),
    pii_allowlist TEXT[] NOT NULL DEFAULT '{}',
    active_taxonomy_version_id UUID NULL,
    data_watermark BIGINT NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_organizations_verified_domains
    ON public.organizations USING GIN (verified_domains);

-- 2. plan_subscriptions
CREATE TABLE IF NOT EXISTS public.plan_subscriptions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL UNIQUE REFERENCES public.organizations(id) ON DELETE CASCADE,
    plan_tier plan_tier_enum NOT NULL DEFAULT 'free',
    monthly_feedback_limit INTEGER NOT NULL DEFAULT 1000 CHECK (monthly_feedback_limit > 0),
    hard_cap_enabled BOOLEAN NOT NULL DEFAULT TRUE,
    grace_overage_pct SMALLINT NOT NULL DEFAULT 0 CHECK (grace_overage_pct BETWEEN 0 AND 50),
    max_users INTEGER NULL,
    max_active_sources INTEGER NULL,
    max_custom_attributes INTEGER NULL,
    observation_lookback_days INTEGER NULL,
    max_saved_reports INTEGER NULL,
    max_dashboards INTEGER NULL,
    entitlements JSONB NOT NULL DEFAULT '{}'::jsonb,
    billing_cycle_anchor DATE NOT NULL DEFAULT CURRENT_DATE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 3. usage_quotas
CREATE TABLE IF NOT EXISTS public.usage_quotas (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    period_month DATE NOT NULL,
    monthly_limit INTEGER NOT NULL,
    items_ingested INTEGER NOT NULL DEFAULT 0 CHECK (items_ingested >= 0),
    items_halted INTEGER NOT NULL DEFAULT 0 CHECK (items_halted >= 0),
    llm_tokens_used BIGINT NOT NULL DEFAULT 0,
    status quota_status_enum NOT NULL DEFAULT 'active',
    warning_notified_at TIMESTAMPTZ NULL,
    halted_at TIMESTAMPTZ NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (organization_id, period_month)
);

CREATE INDEX IF NOT EXISTS idx_usage_quotas_org_month
    ON public.usage_quotas (organization_id, period_month DESC);

-- 4. users (mirrors Supabase auth.users)
CREATE TABLE IF NOT EXISTS public.users (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    email TEXT NOT NULL UNIQUE,
    full_name TEXT NOT NULL,
    avatar_url TEXT NULL,
    mfa_enrolled BOOLEAN NOT NULL DEFAULT FALSE,
    last_seen_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 5. roles
CREATE TABLE IF NOT EXISTS public.roles (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    slug TEXT NOT NULL,
    name TEXT NOT NULL,
    description TEXT NULL,
    is_system BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE NULLS NOT DISTINCT (organization_id, slug)
);

-- 6. permissions
CREATE TABLE IF NOT EXISTS public.permissions (
    slug TEXT PRIMARY KEY,
    category TEXT NOT NULL,
    description TEXT NOT NULL
);

-- 7. role_permissions
CREATE TABLE IF NOT EXISTS public.role_permissions (
    role_id UUID NOT NULL REFERENCES public.roles(id) ON DELETE CASCADE,
    permission_slug TEXT NOT NULL REFERENCES public.permissions(slug) ON DELETE CASCADE,
    PRIMARY KEY (role_id, permission_slug)
);

-- 8. organization_members
CREATE TABLE IF NOT EXISTS public.organization_members (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    role_id UUID NOT NULL REFERENCES public.roles(id) ON DELETE RESTRICT,
    restricted_to_assigned_spaces BOOLEAN NOT NULL DEFAULT FALSE,
    allowed_source_ids UUID[] NULL,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('invited', 'active', 'suspended')),
    invited_by UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    joined_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (organization_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_org_members_user
    ON public.organization_members (user_id);

-- 9. spaces
CREATE TABLE IF NOT EXISTS public.spaces (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    description TEXT NULL,
    is_default BOOLEAN NOT NULL DEFAULT FALSE,
    proactive_insights_enabled BOOLEAN NOT NULL DEFAULT TRUE,
    created_by UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    archived_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_spaces_org_name_active
    ON public.spaces (organization_id, name) WHERE archived_at IS NULL;

-- 10. space_rules
CREATE TABLE IF NOT EXISTS public.space_rules (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    space_id UUID NOT NULL UNIQUE REFERENCES public.spaces(id) ON DELETE CASCADE,
    filter_dsl JSONB NOT NULL DEFAULT '{}'::jsonb,
    version INTEGER NOT NULL DEFAULT 1,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 11. space_members
CREATE TABLE IF NOT EXISTS public.space_members (
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    space_id UUID NOT NULL REFERENCES public.spaces(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (space_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_space_members_org_user
    ON public.space_members (organization_id, user_id);

-- 12. api_keys
CREATE TABLE IF NOT EXISTS public.api_keys (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    key_type TEXT NOT NULL CHECK (key_type IN ('ingestion', 'mcp', 'admin_api')),
    key_prefix TEXT NOT NULL,
    key_hash TEXT NOT NULL UNIQUE,
    scopes TEXT[] NOT NULL,
    allowed_space_ids UUID[] NULL,
    created_by UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    last_used_at TIMESTAMPTZ NULL,
    expires_at TIMESTAMPTZ NULL,
    revoked_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_api_keys_org_active
    ON public.api_keys (organization_id) WHERE revoked_at IS NULL;

-- 13. audit_logs (Partitioned Monthly by created_at)
CREATE TABLE IF NOT EXISTS public.audit_logs (
    id UUID NOT NULL DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    actor_id UUID NULL,
    actor_type TEXT NOT NULL CHECK (actor_type IN ('user', 'api_key', 'mcp', 'system')),
    action TEXT NOT NULL,
    resource_type TEXT NOT NULL,
    resource_id TEXT NULL,
    before_state JSONB NULL,
    after_state JSONB NULL,
    ip_address INET NULL,
    user_agent TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (id, created_at)
) PARTITION BY RANGE (created_at);

CREATE INDEX IF NOT EXISTS idx_audit_org_time
    ON public.audit_logs (organization_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_audit_action
    ON public.audit_logs (organization_id, action, created_at DESC);

-- Create default partition + past 12 months + next 3 months for audit_logs
CREATE TABLE IF NOT EXISTS public.audit_logs_default
    PARTITION OF public.audit_logs DEFAULT;

DO $$
DECLARE
    m_offset INTEGER;
    part_start TIMESTAMPTZ;
    part_end TIMESTAMPTZ;
    part_name TEXT;
BEGIN
    FOR m_offset IN -12..3 LOOP
        part_start := date_trunc('month', NOW() AT TIME ZONE 'UTC') + (m_offset || ' months')::INTERVAL;
        part_end := part_start + INTERVAL '1 month';
        part_name := 'audit_logs_' || to_char(part_start, 'YYYY_MM');
        EXECUTE format(
            'CREATE TABLE IF NOT EXISTS public.%I PARTITION OF public.audit_logs FOR VALUES FROM (%L) TO (%L)',
            part_name,
            part_start AT TIME ZONE 'UTC',
            part_end AT TIME ZONE 'UTC'
        );
    END LOOP;
END $$;

-- 14. gdpr_deletion_requests
CREATE TABLE IF NOT EXISTS public.gdpr_deletion_requests (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    requested_by UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    subject_identifier_type TEXT NOT NULL
        CHECK (subject_identifier_type IN ('author_external_id', 'email_hash', 'feedback_ids')),
    subject_identifier_hash TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'queued'
        CHECK (status IN ('queued', 'processing', 'completed', 'failed')),
    items_deleted_pg INTEGER NOT NULL DEFAULT 0,
    vectors_deleted_chroma INTEGER NOT NULL DEFAULT 0,
    storage_objects_deleted INTEGER NOT NULL DEFAULT 0,
    verification_hash TEXT NULL,
    error_message TEXT NULL,
    requested_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    completed_at TIMESTAMPTZ NULL
);

CREATE INDEX IF NOT EXISTS idx_gdpr_requests_org_time
    ON public.gdpr_deletion_requests (organization_id, requested_at DESC);
