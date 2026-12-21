-- 001_extensions_and_enums.sql
-- Idempotent extensions, shared enums, and non-superuser RLS application roles.

CREATE EXTENSION IF NOT EXISTS "pgcrypto";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";
CREATE EXTENSION IF NOT EXISTS "btree_gin";

DO $$
BEGIN
    CREATE EXTENSION IF NOT EXISTS "pg_cron";
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'pg_cron extension creation skipped: %', SQLERRM;
END $$;

DO $$
BEGIN
    CREATE EXTENSION IF NOT EXISTS "supabase_vault";
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'supabase_vault extension creation skipped: %', SQLERRM;
END $$;

-- All 11 shared enums from Database_Schema.md §2
DO $$ BEGIN
    CREATE TYPE plan_tier_enum AS ENUM ('free', 'enterprise');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE quota_status_enum AS ENUM ('active', 'warning', 'grace_overage', 'halted');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE data_type_enum AS ENUM (
        'nps', 'csat', 'ces', 'custom_survey', 'support_ticket', 'live_chat',
        'app_review', 'product_review', 'public_review', 'social_post',
        'community_post', 'call_transcript', 'crm_note', 'in_app_feedback', 'custom'
    );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE channel_category_enum AS ENUM (
        'survey', 'support', 'review', 'social', 'voice', 'crm_analytics', 'csv_upload', 'api', 'webhook'
    );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE sentiment_enum AS ENUM ('positive', 'neutral', 'negative');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE observation_type_enum AS ENUM ('issue', 'praise');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE observation_status_enum AS ENUM ('active', 'merged', 'archived');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE processing_status_enum AS ENUM (
        'pending', 'transcribing', 'redacting', 'translating', 'classifying',
        'clustering', 'completed', 'quota_halted', 'failed'
    );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE vector_sync_status_enum AS ENUM ('pending', 'synced', 'delete_pending', 'failed');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE anomaly_severity_enum AS ENUM ('low', 'medium', 'high', 'critical');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE story_type_enum AS ENUM ('top_issues', 'top_praises', 'growing_issues', 'feature_requests');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    CREATE TYPE job_status_enum AS ENUM ('pending', 'running', 'completed', 'failed', 'dead_letter');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- Non-superuser, NOBYPASSRLS application roles for tenant_transaction()
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_authenticated') THEN
        CREATE ROLE app_authenticated NOLOGIN NOINHERIT NOBYPASSRLS;
    ELSE
        ALTER ROLE app_authenticated NOLOGIN NOINHERIT NOBYPASSRLS;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_worker') THEN
        CREATE ROLE app_worker NOLOGIN NOINHERIT NOBYPASSRLS;
    ELSE
        ALTER ROLE app_worker NOLOGIN NOINHERIT NOBYPASSRLS;
    END IF;

    -- Allow the current connecting DB role (e.g., postgres) to SET LOCAL ROLE into both roles
    EXECUTE format('GRANT app_authenticated TO %I', current_user);
    EXECUTE format('GRANT app_worker TO %I', current_user);
END $$;

GRANT USAGE ON SCHEMA public TO app_authenticated, app_worker;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'extensions') THEN
        GRANT USAGE ON SCHEMA extensions TO app_authenticated, app_worker;
    END IF;
END $$;
