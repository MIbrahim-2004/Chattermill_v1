"""QA-SEC-01: Live Multi-Tenant Supabase RLS Penetration & Immutability Suite."""
from __future__ import annotations

from datetime import UTC, date, datetime
from uuid import UUID, uuid4

import asyncpg
import pytest
from app.core.config import Settings
from app.core.database import DatabaseManager
from tests.conftest import create_ephemeral_auth_user, delete_ephemeral_auth_user


@pytest.mark.asyncio
async def test_rls_cross_tenant_isolation_and_immutability_qa_sec_01(
    db: DatabaseManager,
    settings: Settings,
) -> None:
    suffix = uuid4().hex[:10]
    org_a = uuid4()
    org_b = uuid4()
    user_a: UUID | None = None
    user_b: UUID | None = None
    viewer_a: UUID | None = None

    try:
        # 1. Create ephemeral Supabase Auth users via Admin API
        user_a = await create_ephemeral_auth_user(
            settings,
            f"test_rls_a_{suffix}@example.com",
            f"StrongPass!{suffix}A",
        )
        user_b = await create_ephemeral_auth_user(
            settings,
            f"test_rls_b_{suffix}@example.com",
            f"StrongPass!{suffix}B",
        )
        viewer_a = await create_ephemeral_auth_user(
            settings,
            f"test_rls_viewer_{suffix}@example.com",
            f"StrongPass!{suffix}V",
        )

        async with db.admin_connection() as conn:
            admin_role_id = await conn.fetchval(
                "SELECT id FROM public.roles WHERE organization_id IS NULL AND slug = 'admin'"
            )
            viewer_role_id = await conn.fetchval(
                "SELECT id FROM public.roles WHERE organization_id IS NULL AND slug = 'viewer'"
            )

            # Seed Org A & Org B
            await conn.execute(
                """
                INSERT INTO public.organizations (id, name, slug)
                VALUES ($1, 'Test Org A', $2), ($3, 'Test Org B', $4)
                """,
                org_a,
                f"test_org_a_{suffix}",
                org_b,
                f"test_org_b_{suffix}",
            )
            await conn.execute(
                """
                INSERT INTO public.users (id, email, full_name)
                VALUES ($1, $2, 'User A'), ($3, $4, 'User B'), ($5, $6, 'Viewer A')
                """,
                user_a,
                f"test_rls_a_{suffix}@example.com",
                user_b,
                f"test_rls_b_{suffix}@example.com",
                viewer_a,
                f"test_rls_viewer_{suffix}@example.com",
            )
            await conn.execute(
                """
                INSERT INTO public.organization_members (organization_id, user_id, role_id, status)
                VALUES ($1, $2, $3, 'active'), ($4, $5, $3, 'active'), ($1, $6, $7, 'active')
                """,
                org_a,
                user_a,
                admin_role_id,
                org_b,
                user_b,
                viewer_a,
                viewer_role_id,
            )

            # Seed tenant-scoped rows for BOTH Org A and Org B
            await conn.execute(
                """
                INSERT INTO public.plan_subscriptions (organization_id, plan_tier, monthly_feedback_limit)
                VALUES ($1, 'enterprise', 100000), ($2, 'enterprise', 200000)
                """,
                org_a,
                org_b,
            )
            await conn.execute(
                """
                INSERT INTO public.usage_quotas (organization_id, period_month, monthly_limit, items_ingested)
                VALUES ($1, $3, 100000, 12), ($2, $3, 200000, 99)
                """,
                org_a,
                org_b,
                date.today().replace(day=1),
            )

            space_a1 = await conn.fetchval(
                "INSERT INTO public.spaces (organization_id, name, is_default) VALUES ($1, 'Space A1', TRUE) RETURNING id",
                org_a,
            )
            space_a2 = await conn.fetchval(
                "INSERT INTO public.spaces (organization_id, name, is_default) VALUES ($1, 'Space A2 Restricted', FALSE) RETURNING id",
                org_a,
            )
            space_b1 = await conn.fetchval(
                "INSERT INTO public.spaces (organization_id, name, is_default) VALUES ($1, 'Space B1 Secret', TRUE) RETURNING id",
                org_b,
            )

            src_a1 = await conn.fetchval(
                """
                INSERT INTO public.data_sources
                    (organization_id, name, slug, channel_category, connector_key, default_data_type)
                VALUES ($1, 'Source A1', 'src_a1', 'survey', 'qualtrics', 'nps') RETURNING id
                """,
                org_a,
            )
            src_a2 = await conn.fetchval(
                """
                INSERT INTO public.data_sources
                    (organization_id, name, slug, channel_category, connector_key, default_data_type)
                VALUES ($1, 'Source A2', 'src_a2', 'support', 'zendesk', 'support_ticket') RETURNING id
                """,
                org_a,
            )
            src_b1 = await conn.fetchval(
                """
                INSERT INTO public.data_sources
                    (organization_id, name, slug, channel_category, connector_key, default_data_type)
                VALUES ($1, 'Source B1', 'src_b1', 'survey', 'qualtrics', 'nps') RETURNING id
                """,
                org_b,
            )

            now = datetime.now(UTC)
            fb_a1 = uuid4()
            fb_a2 = uuid4()
            fb_b1 = uuid4()
            for fb_id, o_id, s_id, txt in [
                (fb_a1, org_a, src_a1, "Tenant A Source 1 feedback"),
                (fb_a2, org_a, src_a2, "Tenant A Source 2 feedback"),
                (fb_b1, org_b, src_b1, "TOP SECRET Tenant B feedback"),
            ]:
                await conn.execute(
                    """
                    INSERT INTO public.feedback_items
                        (id, organization_id, data_source_id, data_type, content_hash,
                         original_text, normalized_text, has_text, score, source_created_at, created_at)
                    VALUES ($1, $2, $3, 'nps', $4, $5, $5, TRUE, 8, $6, $6)
                    """,
                    fb_id,
                    o_id,
                    s_id,
                    f"h_{fb_id.hex}",
                    txt,
                    now,
                )

            # Seed PII redaction row in Org A and Org B
            await conn.execute(
                """
                INSERT INTO public.feedback_pii_redactions
                    (organization_id, feedback_id, feedback_created_at, entity_type, placeholder_token, char_start, char_end, confidence)
                VALUES
                    ($1, $2, $5, 'EMAIL_ADDRESS', '[REDACTED_EMAIL_1]', 0, 10, 0.99),
                    ($3, $4, $5, 'EMAIL_ADDRESS', '[REDACTED_EMAIL_1]', 0, 10, 0.99)
                """,
                org_a,
                fb_a1,
                org_b,
                fb_b1,
                now,
            )

            # Seed Observations, Proactive Stories, Reports, Audit Logs, MCP Audit Logs
            obs_b = await conn.fetchval(
                """
                INSERT INTO public.observations
                    (organization_id, title, summary, observation_type, first_seen_at, last_seen_at)
                VALUES ($1, 'Secret B Issue', 'Confidential B', 'issue', NOW(), NOW()) RETURNING id
                """,
                org_b,
            )
            await conn.execute(
                """
                INSERT INTO public.proactive_stories
                    (organization_id, space_id, story_type, period_start, period_end, headline,
                     executive_summary, metrics_payload, cited_snippet_ids, model_identifier)
                VALUES
                    ($1, $2, 'top_issues', CURRENT_DATE - 7, CURRENT_DATE, 'A1 Story', 'Summary A1', '{}'::jsonb, '{}', 'gemini'),
                    ($1, $3, 'top_issues', CURRENT_DATE - 7, CURRENT_DATE, 'A2 Story', 'Summary A2', '{}'::jsonb, '{}', 'gemini'),
                    ($4, $5, 'top_issues', CURRENT_DATE - 7, CURRENT_DATE, 'B1 Story', 'Summary B1', '{}'::jsonb, '{}', 'gemini')
                """,
                org_a,
                space_a1,
                space_a2,
                org_b,
                space_b1,
            )
            audit_a_id = uuid4()
            await conn.execute(
                """
                INSERT INTO public.audit_logs (id, organization_id, actor_id, actor_type, action, resource_type, created_at)
                VALUES
                    ($1, $2, $3, 'user', 'test.event', 'organizations', $6),
                    (gen_random_uuid(), $4, $5, 'user', 'secret.b', 'organizations', $6)
                """,
                audit_a_id,
                org_a,
                user_a,
                org_b,
                user_b,
                now,
            )
            mcp_a_id = await conn.fetchval(
                """
                INSERT INTO public.mcp_audit_logs
                    (organization_id, tool_name, required_scope, request_params, status, latency_ms)
                VALUES ($1, 'get_metrics', 'mcp_read', '{}'::jsonb, 'success', 12) RETURNING id
                """,
                org_a,
            )

        # =====================================================================
        # 2. PENETRATION CHECKS AS ORG A (app_authenticated)
        # =====================================================================
        async with db.tenant_transaction(org_id=org_a, user_id=user_a, db_role="app_authenticated") as conn:
            # Cross-tenant READ denial across tenant tables
            for tbl, col in [
                ("organizations", "id"),
                ("plan_subscriptions", "organization_id"),
                ("usage_quotas", "organization_id"),
                ("spaces", "organization_id"),
                ("data_sources", "organization_id"),
                ("feedback_items", "organization_id"),
                ("feedback_pii_redactions", "organization_id"),
                ("observations", "organization_id"),
                ("proactive_stories", "organization_id"),
                ("audit_logs", "organization_id"),
            ]:
                cnt = await conn.fetchval(
                    f"SELECT COUNT(*) FROM public.{tbl} WHERE {col} = $1",
                    org_b,
                )
                assert cnt == 0, f"RLS BREACH: Org A read {cnt} rows from Org B in {tbl}!"

            # Org A CAN see its own rows
            assert await conn.fetchval("SELECT COUNT(*) FROM public.feedback_items") == 2
            assert await conn.fetchval("SELECT COUNT(*) FROM public.feedback_pii_redactions") == 1

            # Cross-tenant UPDATE & DELETE targeting Org B MUST affect 0 rows
            upd_res = await conn.execute(
                "UPDATE public.observations SET title = 'HACKED' WHERE id = $1",
                obs_b,
            )
            assert upd_res == "UPDATE 0"

            del_res = await conn.execute(
                "DELETE FROM public.observations WHERE id = $1",
                obs_b,
            )
            assert del_res == "DELETE 0"

        # Cross-tenant INSERT targeting Org B MUST raise InsufficientPrivilegeError (42501)
        with pytest.raises(asyncpg.exceptions.InsufficientPrivilegeError):
            async with db.tenant_transaction(org_id=org_a, user_id=user_a, db_role="app_authenticated") as conn:
                await conn.execute(
                    """
                    INSERT INTO public.observations
                        (organization_id, title, summary, observation_type, first_seen_at, last_seen_at)
                    VALUES ($1, 'Injected', 'Injected', 'issue', NOW(), NOW())
                    """,
                    org_b,
                )

        # Immutable audit_logs UPDATE & DELETE MUST raise InsufficientPrivilegeError (42501)
        with pytest.raises(asyncpg.exceptions.InsufficientPrivilegeError):
            async with db.tenant_transaction(org_id=org_a, user_id=user_a, db_role="app_authenticated") as conn:
                await conn.execute(
                    "UPDATE public.audit_logs SET action = 'tampered' WHERE id = $1",
                    audit_a_id,
                )

        with pytest.raises(asyncpg.exceptions.InsufficientPrivilegeError):
            async with db.tenant_transaction(org_id=org_a, user_id=user_a, db_role="app_authenticated") as conn:
                await conn.execute(
                    "DELETE FROM public.audit_logs WHERE id = $1",
                    audit_a_id,
                )

        with pytest.raises(asyncpg.exceptions.InsufficientPrivilegeError):
            async with db.tenant_transaction(org_id=org_a, user_id=user_a, db_role="app_authenticated") as conn:
                await conn.execute(
                    "DELETE FROM public.mcp_audit_logs WHERE id = $1",
                    mcp_a_id,
                )

        # =====================================================================
        # 3. DATA SOURCE ACL, SPACE ACL & PII VAULT RLS GATES
        # =====================================================================
        # Data Source ACL: restrict to src_a1 only -> must see 1 feedback item, never src_a2
        async with db.tenant_transaction(
            org_id=org_a,
            user_id=user_a,
            allowed_source_ids=[src_a1],
            db_role="app_authenticated",
        ) as conn:
            visible_fb = await conn.fetch("SELECT id FROM public.feedback_items")
            assert [r["id"] for r in visible_fb] == [fb_a1]

        # PII Vault RLS Gate: viewer_a lacks view_pii -> must see 0 rows in feedback_pii_redactions
        async with db.tenant_transaction(org_id=org_a, user_id=viewer_a, db_role="app_authenticated") as conn:
            pii_cnt = await conn.fetchval("SELECT COUNT(*) FROM public.feedback_pii_redactions")
            assert pii_cnt == 0

        # Space ACL: restrict viewer_a to space_a1 only -> cannot see space_a2 or its stories
        async with db.admin_connection() as conn:
            await conn.execute(
                """
                UPDATE public.organization_members
                SET restricted_to_assigned_spaces = TRUE
                WHERE organization_id = $1 AND user_id = $2
                """,
                org_a,
                viewer_a,
            )
            await conn.execute(
                """
                INSERT INTO public.space_members (organization_id, space_id, user_id)
                VALUES ($1, $2, $3)
                """,
                org_a,
                space_a1,
                viewer_a,
            )

        async with db.tenant_transaction(org_id=org_a, user_id=viewer_a, db_role="app_authenticated") as conn:
            visible_spaces = [r["id"] for r in await conn.fetch("SELECT id FROM public.spaces")]
            assert visible_spaces == [space_a1]
            visible_stories = [r["space_id"] for r in await conn.fetch("SELECT space_id FROM public.proactive_stories")]
            assert visible_stories == [space_a1]

    finally:
        # 100% Clean Teardown of all ephemeral DB rows and Supabase Auth users
        async with db.admin_connection() as conn:
            await conn.execute("DELETE FROM public.organizations WHERE id = ANY($1::uuid[])", [org_a, org_b])
        for uid in (user_a, user_b, viewer_a):
            if uid is not None:
                await delete_ephemeral_auth_user(settings, uid)
