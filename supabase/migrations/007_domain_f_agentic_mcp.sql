-- 007_domain_f_agentic_mcp.sql
-- Domain F: Agentic CX Layer & MCP (6 Tables)

-- 40. proactive_stories
CREATE TABLE IF NOT EXISTS public.proactive_stories (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    space_id UUID NOT NULL REFERENCES public.spaces(id) ON DELETE CASCADE,
    story_type story_type_enum NOT NULL,
    period_start DATE NOT NULL,
    period_end DATE NOT NULL,
    headline TEXT NOT NULL,
    executive_summary TEXT NOT NULL,
    metrics_payload JSONB NOT NULL,
    cited_snippet_ids UUID[] NOT NULL,
    model_identifier TEXT NOT NULL,
    prompt_version_id UUID NULL REFERENCES public.ai_model_prompts(id) ON DELETE SET NULL,
    is_pinned BOOLEAN NOT NULL DEFAULT FALSE,
    published_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (space_id, story_type, period_start, period_end)
);

CREATE INDEX IF NOT EXISTS idx_stories_org_space_pub
    ON public.proactive_stories (organization_id, space_id, published_at DESC);

-- 41. story_observations
CREATE TABLE IF NOT EXISTS public.story_observations (
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    story_id UUID NOT NULL REFERENCES public.proactive_stories(id) ON DELETE CASCADE,
    observation_id UUID NOT NULL REFERENCES public.observations(id) ON DELETE CASCADE,
    rank_order SMALLINT NOT NULL,
    period_volume INTEGER NOT NULL,
    prior_period_volume INTEGER NOT NULL,
    delta_pct REAL NULL,
    impact_points REAL NULL,
    PRIMARY KEY (story_id, observation_id)
);

-- 42. lyra_conversations
CREATE TABLE IF NOT EXISTS public.lyra_conversations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    space_id UUID NULL REFERENCES public.spaces(id) ON DELETE SET NULL,
    title TEXT NOT NULL DEFAULT 'New Analysis',
    origin_channel TEXT NOT NULL DEFAULT 'web' CHECK (origin_channel IN ('web', 'slack', 'teams')),
    context_filter_dsl JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_lyra_conv_org_user
    ON public.lyra_conversations (organization_id, user_id, updated_at DESC);

-- 43. lyra_messages
CREATE TABLE IF NOT EXISTS public.lyra_messages (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    conversation_id UUID NOT NULL REFERENCES public.lyra_conversations(id) ON DELETE CASCADE,
    role TEXT NOT NULL CHECK (role IN ('user', 'assistant', 'tool')),
    content TEXT NOT NULL,
    tool_calls JSONB NULL,
    verified_citations JSONB NOT NULL DEFAULT '[]'::jsonb,
    follow_up_suggestions TEXT[] NOT NULL DEFAULT '{}',
    model_identifier TEXT NULL,
    prompt_version_id UUID NULL REFERENCES public.ai_model_prompts(id) ON DELETE SET NULL,
    tokens_input INTEGER NULL,
    tokens_output INTEGER NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_lyra_msg_conv
    ON public.lyra_messages (conversation_id, created_at ASC);

-- 44. lyra_artifacts
CREATE TABLE IF NOT EXISTS public.lyra_artifacts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    conversation_id UUID NOT NULL REFERENCES public.lyra_conversations(id) ON DELETE CASCADE,
    message_id UUID NOT NULL REFERENCES public.lyra_messages(id) ON DELETE CASCADE,
    artifact_type TEXT NOT NULL
        CHECK (artifact_type IN ('chart_spec', 'impact_table', 'executive_brief', 'observation_comparison')),
    title TEXT NOT NULL,
    spec_payload JSONB NOT NULL,
    created_by UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 45. mcp_audit_logs
CREATE TABLE IF NOT EXISTS public.mcp_audit_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID NOT NULL REFERENCES public.organizations(id) ON DELETE CASCADE,
    api_key_id UUID NULL REFERENCES public.api_keys(id) ON DELETE SET NULL,
    oauth_subject_user_id UUID NULL REFERENCES public.users(id) ON DELETE SET NULL,
    client_name TEXT NULL,
    tool_name TEXT NOT NULL,
    required_scope TEXT NOT NULL CHECK (required_scope IN ('mcp_read', 'mcp_act')),
    request_params JSONB NOT NULL,
    response_row_count INTEGER NOT NULL DEFAULT 0,
    status TEXT NOT NULL CHECK (status IN ('success', 'denied', 'error')),
    error_code TEXT NULL,
    latency_ms INTEGER NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_mcp_audit_org_time
    ON public.mcp_audit_logs (organization_id, created_at DESC);
