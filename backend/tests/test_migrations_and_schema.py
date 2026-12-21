"""Verification suite for all 54 tables, RLS enable+force flags, seeds, triggers, and partitioning."""
from __future__ import annotations

from datetime import UTC, datetime
from uuid import uuid4

import asyncpg
import pytest
from app.core.database import DatabaseManager

EXPECTED_54_TABLES = {
    # Domain A (14)
    "organizations",
    "plan_subscriptions",
    "usage_quotas",
    "users",
    "roles",
    "permissions",
    "role_permissions",
    "organization_members",
    "spaces",
    "space_rules",
    "space_members",
    "api_keys",
    "audit_logs",
    "gdpr_deletion_requests",
    # Domain B (6)
    "data_sources",
    "integrations",
    "connector_sync_runs",
    "webhook_events",
    "job_queue",
    "job_dead_letters",
    # Domain C (5)
    "feedback_items",
    "feedback_translations",
    "feedback_pii_redactions",
    "feedback_attributes",
    "attribute_definitions",
    # Domain D (10)
    "taxonomy_versions",
    "categories",
    "themes",
    "theme_rules",
    "ai_model_prompts",
    "feedback_theme_mentions",
    "observations",
    "observation_themes",
    "observation_snippets",
    "observation_merge_history",
    # Domain E (4)
    "daily_metric_rollups",
    "daily_theme_rollups",
    "impact_analysis_cache",
    "anomalies",
    # Domain F (6)
    "proactive_stories",
    "story_observations",
    "lyra_conversations",
    "lyra_messages",
    "lyra_artifacts",
    "mcp_audit_logs",
    # Domain G (9)
    "reports",
    "dashboards",
    "dashboard_widgets",
    "share_links",
    "export_jobs",
    "workflows",
    "workflow_runs",
    "alert_subscriptions",
    "rate_limit_counters",
}


@pytest.mark.asyncio
async def test_all_54_tables_exist_with_rls_enabled_and_forced(db: DatabaseManager) -> None:
    assert len(EXPECTED_54_TABLES) == 54
    async with db.admin_connection() as conn:
        rows = await conn.fetch(
            """
            SELECT c.relname AS table_name,
                   c.relrowsecurity AS rls_enabled,
                   c.relforcerowsecurity AS rls_forced
            FROM pg_class c
            JOIN pg_namespace n ON n.oid = c.relnamespace
            WHERE n.nspname = 'public'
              AND c.relkind IN ('r', 'p')
              AND c.relname = ANY($1::text[])
            """,
            list(EXPECTED_54_TABLES),
        )

    found = {r["table_name"]: (r["rls_enabled"], r["rls_forced"]) for r in rows}
    missing = EXPECTED_54_TABLES - set(found.keys())
    assert not missing, f"Missing tables in public schema: {sorted(missing)}"

    rls_not_enabled = [t for t, (en, _) in found.items() if not en]
    rls_not_forced = [t for t, (_, fo) in found.items() if not fo]
    assert not rls_not_enabled, f"Tables missing ENABLE ROW LEVEL SECURITY: {sorted(rls_not_enabled)}"
    assert not rls_not_forced, f"Tables missing FORCE ROW LEVEL SECURITY: {sorted(rls_not_forced)}"


@pytest.mark.asyncio
async def test_seeds_permissions_roles_and_universal_taxonomy(db: DatabaseManager) -> None:
    async with db.admin_connection() as conn:
        perm_count = await conn.fetchval("SELECT COUNT(*) FROM public.permissions")
        assert perm_count == 21

        role_rows = await conn.fetch(
            """
            SELECT r.slug, COUNT(rp.permission_slug) AS perm_count
            FROM public.roles r
            LEFT JOIN public.role_permissions rp ON rp.role_id = r.id
            WHERE r.organization_id IS NULL AND r.is_system = TRUE
            GROUP BY r.slug
            """
        )
        role_map = {r["slug"]: r["perm_count"] for r in role_rows}
        assert role_map == {"owner": 19, "admin": 18, "editor": 7, "viewer": 3}

        univ_id = await conn.fetchval(
            """
            SELECT id FROM public.taxonomy_versions
            WHERE organization_id IS NULL AND version_tag = 'universal-v1.0' AND is_universal = TRUE
            """
        )
        assert univ_id is not None

        cat_count = await conn.fetchval(
            "SELECT COUNT(*) FROM public.categories WHERE taxonomy_version_id = $1",
            univ_id,
        )
        theme_count = await conn.fetchval(
            "SELECT COUNT(*) FROM public.themes WHERE taxonomy_version_id = $1",
            univ_id,
        )
        fr_theme_count = await conn.fetchval(
            """
            SELECT COUNT(*) FROM public.themes
            WHERE taxonomy_version_id = $1 AND is_feature_request_theme = TRUE
            """,
            univ_id,
        )
        assert cat_count == 12
        assert theme_count == 85
        assert fr_theme_count == 7


@pytest.mark.asyncio
async def test_observation_min_one_theme_trigger_and_historical_partition_routing(
    db: DatabaseManager,
) -> None:
    org_id = uuid4()
    slug = f"test_org_schema_{org_id.hex[:10]}"

    async with db.admin_connection() as conn:
        try:
            # Provision ephemeral org + source + 2 universal themes
            await conn.execute(
                "INSERT INTO public.organizations (id, name, slug) VALUES ($1, $2, $3)",
                org_id,
                "Test Schema Org",
                slug,
            )
            source_id = await conn.fetchval(
                """
                INSERT INTO public.data_sources
                    (organization_id, name, slug, channel_category, connector_key, default_data_type)
                VALUES ($1, 'Historical CSV', 'hist_csv', 'csv_upload', 'csv', 'nps')
                RETURNING id
                """,
                org_id,
            )

            # 1. Verify historical feedback_items insert (year 2023) routes cleanly to feedback_items_default
            hist_ts = datetime(2023, 5, 15, 10, 0, 0, tzinfo=UTC)
            fb_id = uuid4()
            partition_name = await conn.fetchval(
                """
                INSERT INTO public.feedback_items
                    (id, organization_id, data_source_id, data_type, content_hash,
                     original_text, normalized_text, has_text, score, source_created_at, created_at)
                VALUES ($1, $2, $3, 'nps', $4, 'Old 2023 feedback', 'Old 2023 feedback', TRUE, 9, $5, $5)
                RETURNING tableoid::regclass::text
                """,
                fb_id,
                org_id,
                source_id,
                f"hash_{fb_id.hex}",
                hist_ts,
            )
            assert partition_name == "feedback_items_default"

            # 2. Verify trg_observation_themes_min_one prevents removing the last theme on an active observation
            themes = await conn.fetch(
                "SELECT id FROM public.themes WHERE organization_id IS NULL LIMIT 2"
            )
            t1, t2 = themes[0]["id"], themes[1]["id"]
            obs_id = await conn.fetchval(
                """
                INSERT INTO public.observations
                    (organization_id, title, summary, observation_type, status, first_seen_at, last_seen_at)
                VALUES ($1, 'Checkout timeout', 'Apple Pay times out', 'issue', 'active', NOW(), NOW())
                RETURNING id
                """,
                org_id,
            )
            await conn.execute(
                """
                INSERT INTO public.observation_themes (organization_id, observation_id, theme_id, is_primary)
                VALUES ($1, $2, $3, TRUE), ($1, $2, $4, FALSE)
                """,
                org_id,
                obs_id,
                t1,
                t2,
            )

            # Removing 1 of 2 themes MUST succeed
            await conn.execute(
                "DELETE FROM public.observation_themes WHERE observation_id = $1 AND theme_id = $2",
                obs_id,
                t2,
            )

            # Removing the LAST theme MUST raise CheckViolationError with OBSERVATION_MIN_ONE_THEME_REQUIRED
            with pytest.raises(asyncpg.exceptions.CheckViolationError) as exc_info:
                await conn.execute(
                    "DELETE FROM public.observation_themes WHERE observation_id = $1 AND theme_id = $2",
                    obs_id,
                    t1,
                )
            assert "OBSERVATION_MIN_ONE_THEME_REQUIRED" in str(exc_info.value)
        finally:
            await conn.execute("DELETE FROM public.organizations WHERE id = $1", org_id)
