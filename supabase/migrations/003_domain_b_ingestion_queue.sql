-- 003_domain_b_ingestion_queue.sql
-- Domain B: Ingestion, Connectors & Native PostgreSQL Job Queue (6 Tables)

-- 15. data_sources
CREATE TABLE IF NOT EXISTS public.data_sources (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    slug TEXT NOT NULL,
    channel_category channel_category_enum NOT NULL,
    connector_key TEXT NOT NULL,
    default_data_type data_type_enum NOT NULL,
    score_scale_min NUMERIC(6, 2) NULL,
    score_scale_max NUMERIC(6, 2) NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (organization_id, slug)
);

-- 16. integrations
CREATE TABLE IF NOT EXISTS public.integrations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    data_source_id UUID NOT NULL UNIQUE REFERENCES public.data_sources(id) ON DELETE CASCADE,
    connector_key TEXT NOT NULL,
    vault_secret_id UUID NULL,
    webhook_secret_vault_id UUID NULL,
    config JSONB NOT NULL DEFAULT '{}'::jsonb,
    sync_cursor JSONB NULL,
    poll_interval_minutes INTEGER NOT NULL DEFAULT 15 CHECK (poll_interval_minutes >= 5),
    next_sync_at TIMESTAMPTZ NULL,
    last_sync_at TIMESTAMPTZ NULL,
    health_status TEXT NOT NULL DEFAULT 'healthy'
        CHECK (health_status IN ('healthy', 'degraded', 'auth_expired', 'paused')),
    last_error TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_integrations_next_sync
    ON public.integrations (next_sync_at)
    WHERE health_status IN ('healthy', 'degraded');

-- 17. connector_sync_runs
CREATE TABLE IF NOT EXISTS public.connector_sync_runs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    integration_id UUID NOT NULL REFERENCES public.integrations(id) ON DELETE CASCADE,
    trigger_type TEXT NOT NULL CHECK (trigger_type IN ('scheduled', 'manual', 'csv_upload', 'webhook')),
    status TEXT NOT NULL CHECK (status IN ('running', 'succeeded', 'partial', 'failed', 'quota_halted')),
    items_fetched INTEGER NOT NULL DEFAULT 0,
    items_inserted INTEGER NOT NULL DEFAULT 0,
    items_duplicated INTEGER NOT NULL DEFAULT 0,
    items_rejected INTEGER NOT NULL DEFAULT 0,
    error_report_storage_path TEXT NULL,
    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    finished_at TIMESTAMPTZ NULL
);

CREATE INDEX IF NOT EXISTS idx_sync_runs_integration
    ON public.connector_sync_runs (integration_id, started_at DESC);

-- 18. webhook_events
CREATE TABLE IF NOT EXISTS public.webhook_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    integration_id UUID NOT NULL REFERENCES public.integrations(id) ON DELETE CASCADE,
    provider_event_id TEXT NULL,
    signature_valid BOOLEAN NOT NULL,
    headers JSONB NOT NULL DEFAULT '{}'::jsonb,
    payload JSONB NOT NULL,
    processed_at TIMESTAMPTZ NULL,
    received_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_webhook_events_provider
    ON public.webhook_events (integration_id, provider_event_id)
    WHERE provider_event_id IS NOT NULL;

-- 19. job_queue (Native PostgreSQL SKIP LOCKED Queue)
CREATE TABLE IF NOT EXISTS public.job_queue (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    organization_id UUID NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    queue_name TEXT NOT NULL CHECK (queue_name IN ('ingestion', 'nlp_pipeline', 'analytics', 'workflows')),
    job_type TEXT NOT NULL,
    idempotency_key TEXT NULL,
    payload JSONB NOT NULL DEFAULT '{}'::jsonb,
    status job_status_enum NOT NULL DEFAULT 'pending',
    priority SMALLINT NOT NULL DEFAULT 50 CHECK (priority BETWEEN 1 AND 100),
    attempts SMALLINT NOT NULL DEFAULT 0,
    max_attempts SMALLINT NOT NULL DEFAULT 5,
    run_after TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    locked_by TEXT NULL,
    locked_at TIMESTAMPTZ NULL,
    lease_expires_at TIMESTAMPTZ NULL,
    last_error TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_job_queue_claim
    ON public.job_queue (queue_name, priority DESC, run_after ASC, created_at ASC)
    WHERE status = 'pending';

CREATE INDEX IF NOT EXISTS idx_job_queue_lease
    ON public.job_queue (lease_expires_at)
    WHERE status = 'running';

CREATE UNIQUE INDEX IF NOT EXISTS idx_job_queue_idempotency
    ON public.job_queue (organization_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL AND status IN ('pending', 'running');

-- Instant wakeup notification trigger on job enqueue
CREATE OR REPLACE FUNCTION public.notify_job_queue_insert()
RETURNS TRIGGER AS $$
BEGIN
    PERFORM pg_notify('job_queue_' || NEW.queue_name, NEW.id::TEXT);
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_job_queue_notify ON public.job_queue;
CREATE TRIGGER trg_job_queue_notify
    AFTER INSERT ON public.job_queue
    FOR EACH ROW
    EXECUTE FUNCTION public.notify_job_queue_insert();

-- 20. job_dead_letters
CREATE TABLE IF NOT EXISTS public.job_dead_letters (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    original_job_id BIGINT NOT NULL,
    organization_id UUID NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    queue_name TEXT NOT NULL,
    job_type TEXT NOT NULL,
    payload JSONB NOT NULL,
    attempts SMALLINT NOT NULL,
    final_error TEXT NOT NULL,
    failed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    replayed_at TIMESTAMPTZ NULL
);

CREATE INDEX IF NOT EXISTS idx_job_dlq_org_time
    ON public.job_dead_letters (organization_id, failed_at DESC);
