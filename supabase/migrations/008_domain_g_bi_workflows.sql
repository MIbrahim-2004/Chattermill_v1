-- 008_domain_g_bi_workflows.sql
-- Domain G: BI, Reporting, Sharing, Exports, Workflows & Rate Limiting (9 Tables)

-- 46. reports
CREATE TABLE IF NOT EXISTS public.reports (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    space_id UUID NULL REFERENCES public.spaces(id) ON DELETE SET NULL,
    name TEXT NOT NULL,
    description TEXT NULL,
    chart_type TEXT NOT NULL CHECK (
        chart_type IN (
            'line_trend', 'area_trend', 'stacked_bar', 'grouped_bar',
            'diverging_impact', 'kpi_scorecard', 'sentiment_distribution',
            'theme_table', 'observation_table'
        )
    ),
    metric_config JSONB NOT NULL,
    filter_dsl JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_by UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 47. dashboards
CREATE TABLE IF NOT EXISTS public.dashboards (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    space_id UUID NULL REFERENCES public.spaces(id) ON DELETE SET NULL,
    name TEXT NOT NULL,
    description TEXT NULL,
    visibility TEXT NOT NULL DEFAULT 'organization'
        CHECK (visibility IN ('private', 'space_members', 'organization')),
    default_filter_dsl JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_by UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 48. dashboard_widgets
CREATE TABLE IF NOT EXISTS public.dashboard_widgets (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    dashboard_id UUID NOT NULL REFERENCES public.dashboards(id) ON DELETE CASCADE,
    report_id UUID NULL REFERENCES public.reports(id) ON DELETE CASCADE,
    artifact_id UUID NULL REFERENCES public.lyra_artifacts(id) ON DELETE CASCADE,
    title_override TEXT NULL,
    grid_x SMALLINT NOT NULL CHECK (grid_x BETWEEN 0 AND 11),
    grid_y SMALLINT NOT NULL CHECK (grid_y >= 0),
    grid_w SMALLINT NOT NULL CHECK (grid_w BETWEEN 1 AND 12),
    grid_h SMALLINT NOT NULL CHECK (grid_h >= 1),
    ignore_global_filters BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK ((report_id IS NOT NULL)::INTEGER + (artifact_id IS NOT NULL)::INTEGER = 1)
);

-- 49. share_links
CREATE TABLE IF NOT EXISTS public.share_links (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    resource_type TEXT NOT NULL CHECK (resource_type IN ('report', 'dashboard', 'lyra_artifact')),
    resource_id UUID NOT NULL,
    token_hash TEXT NOT NULL UNIQUE,
    passcode_hash TEXT NULL,
    expires_at TIMESTAMPTZ NULL,
    revoked_at TIMESTAMPTZ NULL,
    created_by UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 50. export_jobs
CREATE TABLE IF NOT EXISTS public.export_jobs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    requested_by UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    export_format TEXT NOT NULL CHECK (export_format IN ('csv', 'pdf')),
    target_type TEXT NOT NULL
        CHECK (target_type IN ('feedback_query', 'report', 'dashboard', 'story', 'lyra_artifact')),
    target_config JSONB NOT NULL,
    status TEXT NOT NULL DEFAULT 'queued' CHECK (status IN ('queued', 'processing', 'completed', 'failed')),
    row_count INTEGER NULL,
    storage_path TEXT NULL,
    error_message TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    completed_at TIMESTAMPTZ NULL
);

-- 51. workflows
CREATE TABLE IF NOT EXISTS public.workflows (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    space_id UUID NULL REFERENCES public.spaces(id) ON DELETE SET NULL,
    name TEXT NOT NULL,
    trigger_type TEXT NOT NULL CHECK (
        trigger_type IN (
            'scheduled_digest', 'anomaly_detected', 'metric_threshold', 'theme_volume_threshold'
        )
    ),
    trigger_config JSONB NOT NULL,
    action_type TEXT NOT NULL CHECK (
        action_type IN ('email', 'slack', 'teams', 'jira', 'linear', 'outbound_webhook')
    ),
    action_config JSONB NOT NULL,
    vault_secret_id UUID NULL,
    is_enabled BOOLEAN NOT NULL DEFAULT TRUE,
    next_run_at TIMESTAMPTZ NULL,
    last_triggered_at TIMESTAMPTZ NULL,
    created_by UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 52. workflow_runs
CREATE TABLE IF NOT EXISTS public.workflow_runs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    workflow_id UUID NOT NULL REFERENCES public.workflows(id) ON DELETE CASCADE,
    trigger_event_id UUID NULL,
    status TEXT NOT NULL CHECK (status IN ('running', 'succeeded', 'failed', 'skipped_cooldown')),
    http_status_code SMALLINT NULL,
    response_summary JSONB NULL,
    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    finished_at TIMESTAMPTZ NULL
);

CREATE INDEX IF NOT EXISTS idx_wf_runs_workflow
    ON public.workflow_runs (workflow_id, started_at DESC);

-- 53. alert_subscriptions
CREATE TABLE IF NOT EXISTS public.alert_subscriptions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    space_id UUID NULL REFERENCES public.spaces(id) ON DELETE CASCADE,
    event_types TEXT[] NOT NULL,
    channels TEXT[] NOT NULL DEFAULT '{in_app,email}',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE NULLS NOT DISTINCT (organization_id, user_id, space_id)
);

-- 54. rate_limit_counters (UNLOGGED Distributed Sliding-Window Counter)
CREATE UNLOGGED TABLE IF NOT EXISTS public.rate_limit_counters (
    bucket_key TEXT PRIMARY KEY,
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    scope TEXT NOT NULL,
    request_count INTEGER NOT NULL DEFAULT 1 CHECK (request_count >= 0),
    window_start TIMESTAMPTZ NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_rate_limit_expires
    ON public.rate_limit_counters (expires_at);
