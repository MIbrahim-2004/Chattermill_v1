-- 006_domain_e_analytics.sql
-- Domain E: Analytics, Pre-Aggregated Rollups & Anomalies (4 Tables)

-- 36. daily_metric_rollups
CREATE TABLE IF NOT EXISTS public.daily_metric_rollups (
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    bucket_date DATE NOT NULL,
    data_source_id UUID NOT NULL REFERENCES public.data_sources(id) ON DELETE CASCADE,
    data_type data_type_enum NOT NULL,
    response_count INTEGER NOT NULL DEFAULT 0,
    with_text_count INTEGER NOT NULL DEFAULT 0,
    promoter_count INTEGER NOT NULL DEFAULT 0,
    passive_count INTEGER NOT NULL DEFAULT 0,
    detractor_count INTEGER NOT NULL DEFAULT 0,
    csat_satisfied_count INTEGER NOT NULL DEFAULT 0,
    ces_favorable_count INTEGER NOT NULL DEFAULT 0,
    score_sum NUMERIC(14, 4) NOT NULL DEFAULT 0,
    score_count INTEGER NOT NULL DEFAULT 0,
    pos_mention_count INTEGER NOT NULL DEFAULT 0,
    neu_mention_count INTEGER NOT NULL DEFAULT 0,
    neg_mention_count INTEGER NOT NULL DEFAULT 0,
    unthemed_promoter_count INTEGER NOT NULL DEFAULT 0,
    unthemed_detractor_count INTEGER NOT NULL DEFAULT 0,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (organization_id, bucket_date, data_source_id, data_type)
);

CREATE INDEX IF NOT EXISTS idx_dmr_org_date
    ON public.daily_metric_rollups (organization_id, bucket_date DESC);

-- 37. daily_theme_rollups
CREATE TABLE IF NOT EXISTS public.daily_theme_rollups (
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    bucket_date DATE NOT NULL,
    data_source_id UUID NOT NULL REFERENCES public.data_sources(id) ON DELETE CASCADE,
    data_type data_type_enum NOT NULL,
    theme_id UUID NOT NULL REFERENCES public.themes(id) ON DELETE CASCADE,
    pos_mention_count INTEGER NOT NULL DEFAULT 0,
    neu_mention_count INTEGER NOT NULL DEFAULT 0,
    neg_mention_count INTEGER NOT NULL DEFAULT 0,
    nps_pos_weight_sum NUMERIC(16, 6) NOT NULL DEFAULT 0,
    nps_neg_weight_sum NUMERIC(16, 6) NOT NULL DEFAULT 0,
    score_gain_weight_sum NUMERIC(16, 6) NOT NULL DEFAULT 0,
    score_loss_weight_sum NUMERIC(16, 6) NOT NULL DEFAULT 0,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (organization_id, bucket_date, data_source_id, data_type, theme_id)
);

CREATE INDEX IF NOT EXISTS idx_dtr_org_theme_date
    ON public.daily_theme_rollups (organization_id, theme_id, bucket_date DESC);

-- 38. impact_analysis_cache
CREATE TABLE IF NOT EXISTS public.impact_analysis_cache (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    cache_key TEXT NOT NULL,
    org_data_watermark BIGINT NOT NULL,
    payload JSONB NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (organization_id, cache_key)
);

-- 39. anomalies
CREATE TABLE IF NOT EXISTS public.anomalies (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    space_id UUID NULL REFERENCES public.spaces(id) ON DELETE CASCADE,
    anomaly_type TEXT NOT NULL
        CHECK (anomaly_type IN ('theme_volume_spike', 'theme_negativity_spike', 'metric_drop')),
    metric_name TEXT NOT NULL,
    theme_id UUID NULL REFERENCES public.themes(id) ON DELETE CASCADE,
    severity anomaly_severity_enum NOT NULL,
    observed_value NUMERIC(12, 4) NOT NULL,
    expected_baseline NUMERIC(12, 4) NOT NULL,
    z_score REAL NOT NULL,
    sample_size INTEGER NOT NULL,
    window_start TIMESTAMPTZ NOT NULL,
    window_end TIMESTAMPTZ NOT NULL,
    status TEXT NOT NULL DEFAULT 'open'
        CHECK (status IN ('open', 'acknowledged', 'dismissed', 'resolved')),
    acknowledged_by UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    external_ticket_url TEXT NULL,
    detected_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_anomalies_org_status_time
    ON public.anomalies (organization_id, status, detected_at DESC);
