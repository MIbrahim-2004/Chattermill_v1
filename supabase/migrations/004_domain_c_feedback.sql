-- 004_domain_c_feedback.sql
-- Domain C: Core Feedback & Enrichment (5 Tables)

-- 21. feedback_items (Partitioned Monthly by created_at aligned to source_created_at)
CREATE TABLE IF NOT EXISTS public.feedback_items (
    id UUID NOT NULL DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    data_source_id UUID NOT NULL REFERENCES public.data_sources(id) ON DELETE CASCADE,
    data_type data_type_enum NOT NULL,
    external_id TEXT NULL,
    content_hash TEXT NOT NULL,
    author_external_id TEXT NULL,
    author_email_hash TEXT NULL,
    original_text TEXT NULL,
    normalized_text TEXT NULL,
    has_text BOOLEAN NOT NULL DEFAULT FALSE,
    detected_language TEXT NOT NULL DEFAULT 'en',
    language_confidence REAL NULL,
    score NUMERIC(8, 2) NULL,
    score_scale_min NUMERIC(6, 2) NULL,
    score_scale_max NUMERIC(6, 2) NULL,
    overall_sentiment sentiment_enum NULL,
    is_duplicate BOOLEAN NOT NULL DEFAULT FALSE,
    duplicate_of_id UUID NULL,
    audio_storage_path TEXT NULL,
    processing_status processing_status_enum NOT NULL DEFAULT 'pending',
    vector_sync_status vector_sync_status_enum NOT NULL DEFAULT 'pending',
    taxonomy_version_id UUID NULL,
    search_tsv TSVECTOR GENERATED ALWAYS AS (
        to_tsvector('english', COALESCE(normalized_text, ''))
    ) STORED,
    source_created_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    ingested_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (id, created_at)
) PARTITION BY RANGE (created_at);

CREATE UNIQUE INDEX IF NOT EXISTS idx_feedback_dedup
    ON public.feedback_items (organization_id, data_source_id, content_hash, created_at);

CREATE INDEX IF NOT EXISTS idx_feedback_org_time
    ON public.feedback_items (organization_id, created_at DESC)
    WHERE is_duplicate = FALSE;

CREATE INDEX IF NOT EXISTS idx_feedback_org_source_type
    ON public.feedback_items (organization_id, data_source_id, data_type, created_at DESC)
    WHERE is_duplicate = FALSE;

CREATE INDEX IF NOT EXISTS idx_feedback_author_gdpr
    ON public.feedback_items (organization_id, author_external_id);

CREATE INDEX IF NOT EXISTS idx_feedback_email_gdpr
    ON public.feedback_items (organization_id, author_email_hash);

CREATE INDEX IF NOT EXISTS idx_feedback_search_tsv
    ON public.feedback_items USING GIN (search_tsv);

CREATE INDEX IF NOT EXISTS idx_feedback_trgm
    ON public.feedback_items USING GIN (normalized_text gin_trgm_ops);

CREATE INDEX IF NOT EXISTS idx_feedback_created_brin
    ON public.feedback_items USING BRIN (created_at);

CREATE INDEX IF NOT EXISTS idx_feedback_vector_pending
    ON public.feedback_items (organization_id, vector_sync_status)
    WHERE vector_sync_status <> 'synced';

-- Default partition ensures historical rows (e.g., year 2023) never fail insertion
CREATE TABLE IF NOT EXISTS public.feedback_items_default
    PARTITION OF public.feedback_items DEFAULT;

-- Reusable helper function for monthly partition provisioning (called now and via pg_cron)
CREATE OR REPLACE FUNCTION public.ensure_monthly_partitions(target_ts TIMESTAMPTZ)
RETURNS VOID AS $$
DECLARE
    part_start TIMESTAMPTZ;
    part_end TIMESTAMPTZ;
    fb_part_name TEXT;
    al_part_name TEXT;
BEGIN
    part_start := date_trunc('month', target_ts AT TIME ZONE 'UTC');
    part_end := part_start + INTERVAL '1 month';
    fb_part_name := 'feedback_items_' || to_char(part_start, 'YYYY_MM');
    al_part_name := 'audit_logs_' || to_char(part_start, 'YYYY_MM');

    EXECUTE format(
        'CREATE TABLE IF NOT EXISTS public.%I PARTITION OF public.feedback_items FOR VALUES FROM (%L) TO (%L)',
        fb_part_name,
        part_start AT TIME ZONE 'UTC',
        part_end AT TIME ZONE 'UTC'
    );

    EXECUTE format(
        'CREATE TABLE IF NOT EXISTS public.%I PARTITION OF public.audit_logs FOR VALUES FROM (%L) TO (%L)',
        al_part_name,
        part_start AT TIME ZONE 'UTC',
        part_end AT TIME ZONE 'UTC'
    );
END;
$$ LANGUAGE plpgsql;

DO $$
DECLARE
    m_offset INTEGER;
BEGIN
    FOR m_offset IN -12..3 LOOP
        PERFORM public.ensure_monthly_partitions(NOW() + (m_offset || ' months')::INTERVAL);
    END LOOP;
END $$;

-- 22. feedback_translations
CREATE TABLE IF NOT EXISTS public.feedback_translations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    feedback_id UUID NOT NULL,
    feedback_created_at TIMESTAMPTZ NOT NULL,
    source_language TEXT NOT NULL,
    target_language TEXT NOT NULL DEFAULT 'en',
    original_text TEXT NOT NULL,
    translated_text TEXT NOT NULL,
    translator_model TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (feedback_id, feedback_created_at)
        REFERENCES public.feedback_items(id, created_at) ON DELETE CASCADE,
    UNIQUE (feedback_id, feedback_created_at, target_language)
);

-- 23. feedback_pii_redactions
CREATE TABLE IF NOT EXISTS public.feedback_pii_redactions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    feedback_id UUID NOT NULL,
    feedback_created_at TIMESTAMPTZ NOT NULL,
    entity_type TEXT NOT NULL,
    placeholder_token TEXT NOT NULL,
    char_start INTEGER NOT NULL,
    char_end INTEGER NOT NULL,
    encrypted_original_value BYTEA NULL,
    vault_key_id UUID NULL,
    confidence REAL NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (feedback_id, feedback_created_at)
        REFERENCES public.feedback_items(id, created_at) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_pii_feedback
    ON public.feedback_pii_redactions (organization_id, feedback_id);

-- 24. feedback_attributes
CREATE TABLE IF NOT EXISTS public.feedback_attributes (
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    feedback_id UUID NOT NULL,
    feedback_created_at TIMESTAMPTZ NOT NULL,
    attributes JSONB NOT NULL DEFAULT '{}'::jsonb,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (feedback_id, feedback_created_at),
    FOREIGN KEY (feedback_id, feedback_created_at)
        REFERENCES public.feedback_items(id, created_at) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_feedback_attr_jsonb
    ON public.feedback_attributes USING GIN (attributes jsonb_path_ops);

CREATE INDEX IF NOT EXISTS idx_feedback_attr_org
    ON public.feedback_attributes (organization_id, feedback_created_at DESC);

-- 25. attribute_definitions
CREATE TABLE IF NOT EXISTS public.attribute_definitions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    attribute_key TEXT NOT NULL,
    display_name TEXT NOT NULL,
    value_type TEXT NOT NULL CHECK (value_type IN ('string', 'number', 'boolean', 'date', 'enum')),
    known_values TEXT[] NULL,
    is_pii_sensitive BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (organization_id, attribute_key)
);
