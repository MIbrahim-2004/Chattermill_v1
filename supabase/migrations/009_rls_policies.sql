-- 009_rls_policies.sql
-- Helper functions, privilege grants, and ENABLE + FORCE ROW LEVEL SECURITY across all 54 tables.

-- =============================================================================
-- 1. RLS Context Helper Functions (SECURITY DEFINER avoids policy recursion)
-- =============================================================================
CREATE OR REPLACE FUNCTION public.app_current_org_id()
RETURNS UUID AS $$
    SELECT NULLIF(current_setting('app.current_org_id', true), '')::UUID;
$$ LANGUAGE SQL STABLE;

CREATE OR REPLACE FUNCTION public.app_current_user_id()
RETURNS UUID AS $$
    SELECT COALESCE(
        NULLIF(current_setting('app.current_user_id', true), '')::UUID,
        auth.uid()
    );
$$ LANGUAGE SQL STABLE;

CREATE OR REPLACE FUNCTION public.app_has_permission(perm TEXT)
RETURNS BOOLEAN AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.organization_members om
        JOIN public.role_permissions rp ON rp.role_id = om.role_id
        WHERE om.organization_id = public.app_current_org_id()
          AND om.user_id = public.app_current_user_id()
          AND om.status = 'active'
          AND rp.permission_slug = perm
    );
$$ LANGUAGE SQL STABLE SECURITY DEFINER SET search_path = public;

CREATE OR REPLACE FUNCTION public.app_can_access_space(target_space_id UUID)
RETURNS BOOLEAN AS $$
    SELECT (
        target_space_id IS NULL
        OR NOT EXISTS (
            SELECT 1
            FROM public.organization_members om
            WHERE om.organization_id = public.app_current_org_id()
              AND om.user_id = public.app_current_user_id()
              AND om.restricted_to_assigned_spaces = TRUE
        )
        OR EXISTS (
            SELECT 1
            FROM public.space_members sm
            WHERE sm.space_id = target_space_id
              AND sm.user_id = public.app_current_user_id()
        )
    );
$$ LANGUAGE SQL STABLE SECURITY DEFINER SET search_path = public;

CREATE OR REPLACE FUNCTION public.app_source_allowed(target_source_id UUID)
RETURNS BOOLEAN AS $$
    SELECT (
        NULLIF(current_setting('app.allowed_source_ids', true), '') IS NULL
        OR target_source_id = ANY(
            string_to_array(current_setting('app.allowed_source_ids', true), ',')::UUID[]
        )
    );
$$ LANGUAGE SQL STABLE;

CREATE OR REPLACE FUNCTION public.app_user_in_current_org(target_user_id UUID)
RETURNS BOOLEAN AS $$
    SELECT (
        target_user_id = public.app_current_user_id()
        OR EXISTS (
            SELECT 1
            FROM public.organization_members om
            WHERE om.organization_id = public.app_current_org_id()
              AND om.user_id = target_user_id
        )
    );
$$ LANGUAGE SQL STABLE SECURITY DEFINER SET search_path = public;

GRANT EXECUTE ON FUNCTION public.app_current_org_id() TO app_authenticated, app_worker;
GRANT EXECUTE ON FUNCTION public.app_current_user_id() TO app_authenticated, app_worker;
GRANT EXECUTE ON FUNCTION public.app_has_permission(TEXT) TO app_authenticated, app_worker;
GRANT EXECUTE ON FUNCTION public.app_can_access_space(UUID) TO app_authenticated, app_worker;
GRANT EXECUTE ON FUNCTION public.app_source_allowed(UUID) TO app_authenticated, app_worker;
GRANT EXECUTE ON FUNCTION public.app_user_in_current_org(UUID) TO app_authenticated, app_worker;

-- =============================================================================
-- 2. Base Table & Sequence Grants for Application Roles (with Immutable Revokes)
-- =============================================================================
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO app_authenticated, app_worker;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO app_authenticated, app_worker;

-- Internal migration ledger is inaccessible to runtime roles
REVOKE ALL ON TABLE public.schema_migrations FROM PUBLIC, app_authenticated, app_worker;

-- Enforce append-only immutability at privilege layer in addition to RLS
REVOKE UPDATE, DELETE ON TABLE public.audit_logs FROM app_authenticated, app_worker;
REVOKE UPDATE, DELETE ON TABLE public.mcp_audit_logs FROM app_authenticated, app_worker;
REVOKE INSERT, UPDATE, DELETE ON TABLE public.permissions FROM app_authenticated, app_worker;

-- =============================================================================
-- 3. Enable & Force Row-Level Security on ALL 54 Domain Tables
-- =============================================================================
DO $$
DECLARE
    tbl TEXT;
    all_tables TEXT[] := ARRAY[
        -- Domain A (14)
        'organizations', 'plan_subscriptions', 'usage_quotas', 'users',
        'roles', 'permissions', 'role_permissions', 'organization_members',
        'spaces', 'space_rules', 'space_members', 'api_keys',
        'audit_logs', 'gdpr_deletion_requests',
        -- Domain B (6)
        'data_sources', 'integrations', 'connector_sync_runs',
        'webhook_events', 'job_queue', 'job_dead_letters',
        -- Domain C (5)
        'feedback_items', 'feedback_translations', 'feedback_pii_redactions',
        'feedback_attributes', 'attribute_definitions',
        -- Domain D (10)
        'taxonomy_versions', 'categories', 'themes', 'theme_rules',
        'ai_model_prompts', 'feedback_theme_mentions', 'observations',
        'observation_themes', 'observation_snippets', 'observation_merge_history',
        -- Domain E (4)
        'daily_metric_rollups', 'daily_theme_rollups', 'impact_analysis_cache', 'anomalies',
        -- Domain F (6)
        'proactive_stories', 'story_observations', 'lyra_conversations',
        'lyra_messages', 'lyra_artifacts', 'mcp_audit_logs',
        -- Domain G (9)
        'reports', 'dashboards', 'dashboard_widgets', 'share_links',
        'export_jobs', 'workflows', 'workflow_runs', 'alert_subscriptions',
        'rate_limit_counters'
    ];
BEGIN
    FOREACH tbl IN ARRAY all_tables LOOP
        EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', tbl);
        EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', tbl);
    END LOOP;
END $$;

-- =============================================================================
-- 4. Standard Tenant Isolation Policy Generator (Tables with direct organization_id)
-- =============================================================================
DO $$
DECLARE
    tbl TEXT;
    std_tenant_tables TEXT[] := ARRAY[
        'plan_subscriptions', 'usage_quotas', 'organization_members',
        'space_rules', 'space_members', 'api_keys', 'gdpr_deletion_requests',
        'integrations', 'connector_sync_runs', 'webhook_events',
        'job_queue', 'job_dead_letters',
        'feedback_translations', 'feedback_attributes', 'attribute_definitions',
        'theme_rules', 'feedback_theme_mentions', 'observations',
        'observation_themes', 'observation_snippets', 'observation_merge_history',
        'impact_analysis_cache', 'story_observations',
        'lyra_conversations', 'lyra_messages', 'lyra_artifacts',
        'reports', 'dashboards', 'dashboard_widgets', 'share_links',
        'export_jobs', 'workflows', 'workflow_runs', 'alert_subscriptions',
        'rate_limit_counters'
    ];
BEGIN
    FOREACH tbl IN ARRAY std_tenant_tables LOOP
        EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', tbl || '_tenant_isolation', tbl);
        EXECUTE format(
            'CREATE POLICY %I ON public.%I FOR ALL TO app_authenticated, app_worker '
            'USING (organization_id = public.app_current_org_id()) '
            'WITH CHECK (organization_id = public.app_current_org_id())',
            tbl || '_tenant_isolation', tbl
        );
    END LOOP;
END $$;

-- =============================================================================
-- 5. Specialized Policies (Org Root, Users, Permissions, Roles, ACLs, PII, Audit, Taxonomy)
-- =============================================================================

-- organizations (keyed by id)
DROP POLICY IF EXISTS organizations_tenant_isolation ON public.organizations;
CREATE POLICY organizations_tenant_isolation ON public.organizations
    FOR ALL TO app_authenticated, app_worker
    USING (id = public.app_current_org_id())
    WITH CHECK (id = public.app_current_org_id());

-- users (visible to co-members in current org or self)
DROP POLICY IF EXISTS users_org_visibility ON public.users;
CREATE POLICY users_org_visibility ON public.users
    FOR SELECT TO app_authenticated, app_worker
    USING (public.app_user_in_current_org(id));

DROP POLICY IF EXISTS users_self_update ON public.users;
CREATE POLICY users_self_update ON public.users
    FOR UPDATE TO app_authenticated, app_worker
    USING (id = public.app_current_user_id())
    WITH CHECK (id = public.app_current_user_id());

-- permissions (global read-only catalog)
DROP POLICY IF EXISTS permissions_global_read ON public.permissions;
CREATE POLICY permissions_global_read ON public.permissions
    FOR SELECT TO app_authenticated, app_worker
    USING (TRUE);

-- roles (built-in system roles readable by all; custom roles strictly tenant-scoped)
DROP POLICY IF EXISTS roles_read ON public.roles;
CREATE POLICY roles_read ON public.roles
    FOR SELECT TO app_authenticated, app_worker
    USING (organization_id IS NULL OR organization_id = public.app_current_org_id());

DROP POLICY IF EXISTS roles_tenant_mutate ON public.roles;
CREATE POLICY roles_tenant_mutate ON public.roles
    FOR ALL TO app_authenticated, app_worker
    USING (organization_id = public.app_current_org_id())
    WITH CHECK (organization_id = public.app_current_org_id());

-- role_permissions (follows parent role visibility)
DROP POLICY IF EXISTS role_permissions_read ON public.role_permissions;
CREATE POLICY role_permissions_read ON public.role_permissions
    FOR SELECT TO app_authenticated, app_worker
    USING (
        EXISTS (
            SELECT 1 FROM public.roles r
            WHERE r.id = role_permissions.role_id
              AND (r.organization_id IS NULL OR r.organization_id = public.app_current_org_id())
        )
    );

DROP POLICY IF EXISTS role_permissions_tenant_mutate ON public.role_permissions;
CREATE POLICY role_permissions_tenant_mutate ON public.role_permissions
    FOR ALL TO app_authenticated, app_worker
    USING (
        EXISTS (
            SELECT 1 FROM public.roles r
            WHERE r.id = role_permissions.role_id
              AND r.organization_id = public.app_current_org_id()
        )
    )
    WITH CHECK (
        EXISTS (
            SELECT 1 FROM public.roles r
            WHERE r.id = role_permissions.role_id
              AND r.organization_id = public.app_current_org_id()
        )
    );

-- spaces (Space-scoped visibility for restricted members)
DROP POLICY IF EXISTS spaces_read ON public.spaces;
CREATE POLICY spaces_read ON public.spaces
    FOR SELECT TO app_authenticated
    USING (
        organization_id = public.app_current_org_id()
        AND public.app_can_access_space(id)
    );

DROP POLICY IF EXISTS spaces_mutate ON public.spaces;
CREATE POLICY spaces_mutate ON public.spaces
    FOR ALL TO app_authenticated
    USING (organization_id = public.app_current_org_id() AND public.app_has_permission('manage_spaces'))
    WITH CHECK (organization_id = public.app_current_org_id() AND public.app_has_permission('manage_spaces'));

DROP POLICY IF EXISTS spaces_worker_all ON public.spaces;
CREATE POLICY spaces_worker_all ON public.spaces
    FOR ALL TO app_worker
    USING (organization_id = public.app_current_org_id())
    WITH CHECK (organization_id = public.app_current_org_id());

-- data_sources (Tenant + Data Source ACL)
DROP POLICY IF EXISTS data_sources_read ON public.data_sources;
CREATE POLICY data_sources_read ON public.data_sources
    FOR SELECT TO app_authenticated
    USING (
        organization_id = public.app_current_org_id()
        AND public.app_source_allowed(id)
    );

DROP POLICY IF EXISTS data_sources_mutate ON public.data_sources;
CREATE POLICY data_sources_mutate ON public.data_sources
    FOR ALL TO app_authenticated
    USING (organization_id = public.app_current_org_id() AND public.app_has_permission('manage_integrations'))
    WITH CHECK (organization_id = public.app_current_org_id() AND public.app_has_permission('manage_integrations'));

DROP POLICY IF EXISTS data_sources_worker_all ON public.data_sources;
CREATE POLICY data_sources_worker_all ON public.data_sources
    FOR ALL TO app_worker
    USING (organization_id = public.app_current_org_id())
    WITH CHECK (organization_id = public.app_current_org_id());

-- feedback_items (Tenant + Data Source ACL on read; tenant-scoped write for worker/auth)
DROP POLICY IF EXISTS feedback_items_tenant_read ON public.feedback_items;
CREATE POLICY feedback_items_tenant_read ON public.feedback_items
    FOR SELECT TO app_authenticated
    USING (
        organization_id = public.app_current_org_id()
        AND public.app_source_allowed(data_source_id)
    );

DROP POLICY IF EXISTS feedback_items_tenant_insert ON public.feedback_items;
CREATE POLICY feedback_items_tenant_insert ON public.feedback_items
    FOR INSERT TO app_authenticated
    WITH CHECK (organization_id = public.app_current_org_id());

DROP POLICY IF EXISTS feedback_items_tenant_write ON public.feedback_items;
CREATE POLICY feedback_items_tenant_write ON public.feedback_items
    FOR ALL TO app_worker
    USING (organization_id = public.app_current_org_id())
    WITH CHECK (organization_id = public.app_current_org_id());

-- daily_metric_rollups & daily_theme_rollups (Tenant + Data Source ACL)
DROP POLICY IF EXISTS daily_metric_rollups_read ON public.daily_metric_rollups;
CREATE POLICY daily_metric_rollups_read ON public.daily_metric_rollups
    FOR SELECT TO app_authenticated
    USING (
        organization_id = public.app_current_org_id()
        AND public.app_source_allowed(data_source_id)
    );

DROP POLICY IF EXISTS daily_metric_rollups_worker_all ON public.daily_metric_rollups;
CREATE POLICY daily_metric_rollups_worker_all ON public.daily_metric_rollups
    FOR ALL TO app_worker
    USING (organization_id = public.app_current_org_id())
    WITH CHECK (organization_id = public.app_current_org_id());

DROP POLICY IF EXISTS daily_theme_rollups_read ON public.daily_theme_rollups;
CREATE POLICY daily_theme_rollups_read ON public.daily_theme_rollups
    FOR SELECT TO app_authenticated
    USING (
        organization_id = public.app_current_org_id()
        AND public.app_source_allowed(data_source_id)
    );

DROP POLICY IF EXISTS daily_theme_rollups_worker_all ON public.daily_theme_rollups;
CREATE POLICY daily_theme_rollups_worker_all ON public.daily_theme_rollups
    FOR ALL TO app_worker
    USING (organization_id = public.app_current_org_id())
    WITH CHECK (organization_id = public.app_current_org_id());

-- proactive_stories & anomalies (Tenant + Space Isolation)
DROP POLICY IF EXISTS stories_space_isolation ON public.proactive_stories;
CREATE POLICY stories_space_isolation ON public.proactive_stories
    FOR SELECT TO app_authenticated
    USING (
        organization_id = public.app_current_org_id()
        AND public.app_can_access_space(space_id)
    );

DROP POLICY IF EXISTS stories_pin_update ON public.proactive_stories;
CREATE POLICY stories_pin_update ON public.proactive_stories
    FOR UPDATE TO app_authenticated
    USING (organization_id = public.app_current_org_id() AND public.app_can_access_space(space_id))
    WITH CHECK (organization_id = public.app_current_org_id() AND public.app_can_access_space(space_id));

DROP POLICY IF EXISTS stories_worker_all ON public.proactive_stories;
CREATE POLICY stories_worker_all ON public.proactive_stories
    FOR ALL TO app_worker
    USING (organization_id = public.app_current_org_id())
    WITH CHECK (organization_id = public.app_current_org_id());

DROP POLICY IF EXISTS anomalies_space_isolation ON public.anomalies;
CREATE POLICY anomalies_space_isolation ON public.anomalies
    FOR SELECT TO app_authenticated
    USING (
        organization_id = public.app_current_org_id()
        AND public.app_can_access_space(space_id)
    );

DROP POLICY IF EXISTS anomalies_auth_update ON public.anomalies;
CREATE POLICY anomalies_auth_update ON public.anomalies
    FOR UPDATE TO app_authenticated
    USING (organization_id = public.app_current_org_id() AND public.app_can_access_space(space_id))
    WITH CHECK (organization_id = public.app_current_org_id() AND public.app_can_access_space(space_id));

DROP POLICY IF EXISTS anomalies_worker_all ON public.anomalies;
CREATE POLICY anomalies_worker_all ON public.anomalies
    FOR ALL TO app_worker
    USING (organization_id = public.app_current_org_id())
    WITH CHECK (organization_id = public.app_current_org_id());

-- feedback_pii_redactions (Strictly gated by view_pii permission for app_authenticated)
DROP POLICY IF EXISTS pii_vault_read_gate ON public.feedback_pii_redactions;
CREATE POLICY pii_vault_read_gate ON public.feedback_pii_redactions
    FOR SELECT TO app_authenticated
    USING (
        organization_id = public.app_current_org_id()
        AND public.app_has_permission('view_pii')
    );

DROP POLICY IF EXISTS pii_vault_worker_all ON public.feedback_pii_redactions;
CREATE POLICY pii_vault_worker_all ON public.feedback_pii_redactions
    FOR ALL TO app_worker
    USING (organization_id = public.app_current_org_id())
    WITH CHECK (organization_id = public.app_current_org_id());

-- audit_logs (Immutable Append-Only: SELECT + INSERT only, ZERO UPDATE/DELETE policies)
DROP POLICY IF EXISTS audit_logs_read ON public.audit_logs;
CREATE POLICY audit_logs_read ON public.audit_logs
    FOR SELECT TO app_authenticated
    USING (
        organization_id = public.app_current_org_id()
        AND public.app_has_permission('view_audit_logs')
    );

DROP POLICY IF EXISTS audit_logs_worker_read ON public.audit_logs;
CREATE POLICY audit_logs_worker_read ON public.audit_logs
    FOR SELECT TO app_worker
    USING (organization_id = public.app_current_org_id());

DROP POLICY IF EXISTS audit_logs_append_only ON public.audit_logs;
CREATE POLICY audit_logs_append_only ON public.audit_logs
    FOR INSERT TO app_authenticated, app_worker
    WITH CHECK (organization_id = public.app_current_org_id());

-- mcp_audit_logs (Immutable Append-Only: SELECT + INSERT only, ZERO UPDATE/DELETE policies)
DROP POLICY IF EXISTS mcp_audit_logs_read ON public.mcp_audit_logs;
CREATE POLICY mcp_audit_logs_read ON public.mcp_audit_logs
    FOR SELECT TO app_authenticated
    USING (
        organization_id = public.app_current_org_id()
        AND public.app_has_permission('view_audit_logs')
    );

DROP POLICY IF EXISTS mcp_audit_logs_worker_read ON public.mcp_audit_logs;
CREATE POLICY mcp_audit_logs_worker_read ON public.mcp_audit_logs
    FOR SELECT TO app_worker
    USING (organization_id = public.app_current_org_id());

DROP POLICY IF EXISTS mcp_audit_logs_append_only ON public.mcp_audit_logs;
CREATE POLICY mcp_audit_logs_append_only ON public.mcp_audit_logs
    FOR INSERT TO app_authenticated, app_worker
    WITH CHECK (organization_id = public.app_current_org_id());

-- Universal vs. Bespoke Taxonomy tables (taxonomy_versions, categories, themes, ai_model_prompts)
DROP POLICY IF EXISTS taxonomy_versions_read ON public.taxonomy_versions;
CREATE POLICY taxonomy_versions_read ON public.taxonomy_versions
    FOR SELECT TO app_authenticated, app_worker
    USING (organization_id IS NULL OR organization_id = public.app_current_org_id());

DROP POLICY IF EXISTS taxonomy_versions_mutate ON public.taxonomy_versions;
CREATE POLICY taxonomy_versions_mutate ON public.taxonomy_versions
    FOR ALL TO app_authenticated
    USING (organization_id = public.app_current_org_id() AND public.app_has_permission('manage_themes'))
    WITH CHECK (organization_id = public.app_current_org_id() AND public.app_has_permission('manage_themes'));

DROP POLICY IF EXISTS taxonomy_versions_worker_all ON public.taxonomy_versions;
CREATE POLICY taxonomy_versions_worker_all ON public.taxonomy_versions
    FOR ALL TO app_worker
    USING (organization_id = public.app_current_org_id())
    WITH CHECK (organization_id = public.app_current_org_id());

DROP POLICY IF EXISTS categories_read ON public.categories;
CREATE POLICY categories_read ON public.categories
    FOR SELECT TO app_authenticated, app_worker
    USING (organization_id IS NULL OR organization_id = public.app_current_org_id());

DROP POLICY IF EXISTS categories_mutate ON public.categories;
CREATE POLICY categories_mutate ON public.categories
    FOR ALL TO app_authenticated
    USING (organization_id = public.app_current_org_id() AND public.app_has_permission('manage_themes'))
    WITH CHECK (organization_id = public.app_current_org_id() AND public.app_has_permission('manage_themes'));

DROP POLICY IF EXISTS categories_worker_all ON public.categories;
CREATE POLICY categories_worker_all ON public.categories
    FOR ALL TO app_worker
    USING (organization_id = public.app_current_org_id())
    WITH CHECK (organization_id = public.app_current_org_id());

DROP POLICY IF EXISTS themes_universal_or_tenant_read ON public.themes;
CREATE POLICY themes_universal_or_tenant_read ON public.themes
    FOR SELECT TO app_authenticated, app_worker
    USING (organization_id IS NULL OR organization_id = public.app_current_org_id());

DROP POLICY IF EXISTS themes_tenant_mutate ON public.themes;
CREATE POLICY themes_tenant_mutate ON public.themes
    FOR ALL TO app_authenticated
    USING (organization_id = public.app_current_org_id() AND public.app_has_permission('manage_themes'))
    WITH CHECK (organization_id = public.app_current_org_id() AND public.app_has_permission('manage_themes'));

DROP POLICY IF EXISTS themes_worker_all ON public.themes;
CREATE POLICY themes_worker_all ON public.themes
    FOR ALL TO app_worker
    USING (organization_id = public.app_current_org_id())
    WITH CHECK (organization_id = public.app_current_org_id());

DROP POLICY IF EXISTS ai_model_prompts_read ON public.ai_model_prompts;
CREATE POLICY ai_model_prompts_read ON public.ai_model_prompts
    FOR SELECT TO app_authenticated, app_worker
    USING (organization_id IS NULL OR organization_id = public.app_current_org_id());

DROP POLICY IF EXISTS ai_model_prompts_tenant_mutate ON public.ai_model_prompts;
CREATE POLICY ai_model_prompts_tenant_mutate ON public.ai_model_prompts
    FOR ALL TO app_authenticated, app_worker
    USING (organization_id = public.app_current_org_id())
    WITH CHECK (organization_id = public.app_current_org_id());
