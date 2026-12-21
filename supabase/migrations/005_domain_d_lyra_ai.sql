-- 005_domain_d_lyra_ai.sql
-- Domain D: Lyra AI Intelligence & Governance (10 Tables)

-- 26. taxonomy_versions
CREATE TABLE IF NOT EXISTS public.taxonomy_versions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    version_tag TEXT NOT NULL,
    is_universal BOOLEAN NOT NULL DEFAULT FALSE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    embedding_model TEXT NOT NULL DEFAULT 'BAAI/bge-m3',
    absa_model_identifier TEXT NOT NULL,
    override_rate_30d REAL NULL,
    created_by UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_taxonomy_version_org_tag
    ON public.taxonomy_versions (organization_id, version_tag) NULLS NOT DISTINCT;

-- Add deferred FKs on organizations and feedback_items idempotently
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint WHERE conname = 'fk_organizations_active_taxonomy_version'
    ) THEN
        ALTER TABLE public.organizations
            ADD CONSTRAINT fk_organizations_active_taxonomy_version
            FOREIGN KEY (active_taxonomy_version_id)
            REFERENCES public.taxonomy_versions(id) ON DELETE SET NULL;
    END IF;
END $$;

-- 27. categories
CREATE TABLE IF NOT EXISTS public.categories (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    taxonomy_version_id UUID NOT NULL REFERENCES public.taxonomy_versions(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    description TEXT NULL,
    display_order SMALLINT NOT NULL DEFAULT 0,
    archived_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_categories_version_name_active
    ON public.categories (taxonomy_version_id, name) WHERE archived_at IS NULL;

-- 28. themes
CREATE TABLE IF NOT EXISTS public.themes (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    taxonomy_version_id UUID NOT NULL REFERENCES public.taxonomy_versions(id) ON DELETE CASCADE,
    category_id UUID NOT NULL REFERENCES public.categories(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    description TEXT NOT NULL,
    is_custom BOOLEAN NOT NULL DEFAULT FALSE,
    is_feature_request_theme BOOLEAN NOT NULL DEFAULT FALSE,
    archived_at TIMESTAMPTZ NULL,
    created_by UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_themes_version_cat_name_active
    ON public.themes (taxonomy_version_id, category_id, name) WHERE archived_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_themes_org_active
    ON public.themes (organization_id, taxonomy_version_id) WHERE archived_at IS NULL;

-- 29. theme_rules
CREATE TABLE IF NOT EXISTS public.theme_rules (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    theme_id UUID NOT NULL REFERENCES public.themes(id) ON DELETE CASCADE,
    rule_type TEXT NOT NULL CHECK (rule_type IN ('boolean_query', 'semantic_examples', 'regex_exclude')),
    boolean_expression TEXT NULL,
    positive_examples TEXT[] NOT NULL DEFAULT '{}',
    negative_examples TEXT[] NOT NULL DEFAULT '{}',
    min_similarity_threshold REAL NOT NULL DEFAULT 0.72
        CHECK (min_similarity_threshold BETWEEN 0.30 AND 0.99),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 35. ai_model_prompts (created before feedback_theme_mentions for FK reference)
CREATE TABLE IF NOT EXISTS public.ai_model_prompts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    prompt_key TEXT NOT NULL,
    version INTEGER NOT NULL,
    model_identifier TEXT NOT NULL,
    template_hash TEXT NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE NULLS NOT DISTINCT (organization_id, prompt_key, version)
);

-- 30. feedback_theme_mentions
CREATE TABLE IF NOT EXISTS public.feedback_theme_mentions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    feedback_id UUID NOT NULL,
    feedback_created_at TIMESTAMPTZ NOT NULL,
    theme_id UUID NOT NULL REFERENCES public.themes(id) ON DELETE CASCADE,
    taxonomy_version_id UUID NOT NULL REFERENCES public.taxonomy_versions(id),
    sentiment sentiment_enum NOT NULL,
    sentiment_score REAL NOT NULL CHECK (sentiment_score BETWEEN -1.0 AND 1.0),
    confidence REAL NOT NULL CHECK (confidence BETWEEN 0.0 AND 1.0),
    assignment_source TEXT NOT NULL DEFAULT 'lyra_ai'
        CHECK (assignment_source IN ('lyra_ai', 'custom_rule', 'human_override')),
    model_identifier TEXT NOT NULL,
    prompt_version_id UUID NULL REFERENCES public.ai_model_prompts(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (feedback_id, feedback_created_at)
        REFERENCES public.feedback_items(id, created_at) ON DELETE CASCADE,
    UNIQUE (feedback_id, feedback_created_at, theme_id)
);

CREATE INDEX IF NOT EXISTS idx_ftm_org_theme_time
    ON public.feedback_theme_mentions (organization_id, theme_id, feedback_created_at DESC)
    INCLUDE (sentiment, confidence);

CREATE INDEX IF NOT EXISTS idx_ftm_org_time_sent
    ON public.feedback_theme_mentions (organization_id, feedback_created_at DESC, sentiment);

-- 31. observations
CREATE TABLE IF NOT EXISTS public.observations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    summary TEXT NOT NULL,
    observation_type observation_type_enum NOT NULL,
    status observation_status_enum NOT NULL DEFAULT 'active',
    merged_into_observation_id UUID NULL REFERENCES public.observations(id) ON DELETE SET NULL,
    is_manually_curated BOOLEAN NOT NULL DEFAULT FALSE,
    snippet_count INTEGER NOT NULL DEFAULT 0 CHECK (snippet_count >= 0),
    first_seen_at TIMESTAMPTZ NOT NULL,
    last_seen_at TIMESTAMPTZ NOT NULL,
    trend_wow_pct REAL NULL,
    external_ticket_urls JSONB NOT NULL DEFAULT '[]'::jsonb,
    vector_sync_status vector_sync_status_enum NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_obs_org_status_vol
    ON public.observations (organization_id, status, snippet_count DESC);

CREATE INDEX IF NOT EXISTS idx_obs_org_last_seen
    ON public.observations (organization_id, last_seen_at DESC)
    WHERE status = 'active';

-- 32. observation_themes (Enforces >= 1 Linked Theme Invariant)
CREATE TABLE IF NOT EXISTS public.observation_themes (
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    observation_id UUID NOT NULL REFERENCES public.observations(id) ON DELETE CASCADE,
    theme_id UUID NOT NULL REFERENCES public.themes(id) ON DELETE CASCADE,
    is_primary BOOLEAN NOT NULL DEFAULT FALSE,
    linked_by UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (observation_id, theme_id)
);

CREATE INDEX IF NOT EXISTS idx_obs_themes_theme
    ON public.observation_themes (organization_id, theme_id);

CREATE OR REPLACE FUNCTION public.check_observation_min_one_theme()
RETURNS TRIGGER AS $$
DECLARE
    obs_status observation_status_enum;
    remaining_count INTEGER;
BEGIN
    SELECT status INTO obs_status FROM public.observations WHERE id = OLD.observation_id;
    -- Allow deletion if parent observation is being archived/merged/deleted
    IF obs_status IS NULL OR obs_status <> 'active' THEN
        RETURN OLD;
    END IF;
    SELECT COUNT(*) INTO remaining_count
    FROM public.observation_themes
    WHERE observation_id = OLD.observation_id AND theme_id <> OLD.theme_id;
    IF remaining_count < 1 THEN
        RAISE EXCEPTION 'OBSERVATION_MIN_ONE_THEME_REQUIRED: Active observation % must remain linked to at least 1 theme', OLD.observation_id
            USING ERRCODE = 'check_violation';
    END IF;
    RETURN OLD;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_observation_themes_min_one ON public.observation_themes;
CREATE TRIGGER trg_observation_themes_min_one
    BEFORE DELETE ON public.observation_themes
    FOR EACH ROW
    EXECUTE FUNCTION public.check_observation_min_one_theme();

-- 33. observation_snippets
CREATE TABLE IF NOT EXISTS public.observation_snippets (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    observation_id UUID NOT NULL REFERENCES public.observations(id) ON DELETE CASCADE,
    feedback_id UUID NOT NULL,
    feedback_created_at TIMESTAMPTZ NOT NULL,
    snippet_text TEXT NOT NULL,
    char_start INTEGER NOT NULL CHECK (char_start >= 0),
    char_end INTEGER NOT NULL CHECK (char_end > char_start),
    original_char_start INTEGER NULL,
    original_char_end INTEGER NULL,
    sentiment sentiment_enum NOT NULL,
    similarity_to_centroid REAL NOT NULL CHECK (similarity_to_centroid BETWEEN -1.0 AND 1.0),
    removed_at TIMESTAMPTZ NULL,
    removed_by UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    do_not_reassign BOOLEAN NOT NULL DEFAULT FALSE,
    vector_sync_status vector_sync_status_enum NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (feedback_id, feedback_created_at)
        REFERENCES public.feedback_items(id, created_at) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_snippets_obs_active
    ON public.observation_snippets (organization_id, observation_id, feedback_created_at DESC)
    WHERE removed_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_snippets_feedback
    ON public.observation_snippets (organization_id, feedback_id, feedback_created_at);

CREATE UNIQUE INDEX IF NOT EXISTS idx_snippets_no_dup_active
    ON public.observation_snippets (observation_id, feedback_id, char_start, char_end)
    WHERE removed_at IS NULL;

-- 34. observation_merge_history
CREATE TABLE IF NOT EXISTS public.observation_merge_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    target_observation_id UUID NOT NULL REFERENCES public.observations(id) ON DELETE CASCADE,
    source_observation_ids UUID[] NOT NULL,
    source_snapshots JSONB NOT NULL,
    snippets_moved_count INTEGER NOT NULL,
    merged_by UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    merged_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
