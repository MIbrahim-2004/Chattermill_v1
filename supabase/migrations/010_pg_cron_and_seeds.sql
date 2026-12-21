-- 010_pg_cron_and_seeds.sql
-- Idempotent seeds: 21 permissions, 4 system roles, role_permissions matrix,
-- Universal Taxonomy (12 categories, 85 themes), global prompts, and 10 pg_cron schedules.

-- =============================================================================
-- 1. Seed All 21 Canonical RBAC Permissions (features.md §2)
-- =============================================================================
INSERT INTO public.permissions (slug, category, description) VALUES
    ('view_feedback', 'Data Access', 'Read feedback feed, search feedback, inspect metadata within allowed Spaces/Sources'),
    ('view_analytics', 'Data Access', 'View metrics, dashboards, reports, impact analysis, anomalies, proactive stories'),
    ('view_pii', 'Privacy', 'Reveal unredacted PII from encrypted vault for authorized compliance reviews'),
    ('edit_observations', 'Curation', 'Rename Observations and add/remove linked Themes enforcing >= 1 theme invariant'),
    ('manage_observations', 'Curation', 'Remove individual Snippets and execute irreversible Merge Observations'),
    ('manage_themes', 'Taxonomy', 'Create, edit, rename, archive custom Themes, edit query rules, trigger backfill'),
    ('manage_spaces', 'Workspaces', 'Create, edit, archive Spaces, define filter rules, assign Space members'),
    ('manage_reports', 'Reporting', 'Create, edit, delete custom Reports and Dashboards'),
    ('share_externally', 'Reporting', 'Generate, rotate, and revoke token-scoped external read-only share links'),
    ('export_data', 'Data Export', 'Initiate audited CSV and PDF exports'),
    ('use_lyra_agent', 'Agentic CX', 'Start Lyra Agent conversations, ask follow-ups, generate and share artifacts'),
    ('manage_workflows', 'Automation', 'Create, edit, enable/disable, delete scheduled digests, anomaly alerts, Jira/Linear/Webhook actions'),
    ('manage_integrations', 'Ingestion', 'Connect/disconnect channels, configure OAuth/webhooks, run CSV imports, trigger syncs'),
    ('manage_api_keys', 'Developer', 'Issue, scope, rotate, and revoke Ingestion API keys and MCP Server tokens'),
    ('manage_users', 'Identity', 'Invite/deactivate members, assign roles, configure SSO (SAML/OIDC) and MFA policies'),
    ('manage_roles', 'Identity', 'Create, edit, and delete Custom Roles and modify role_permissions mappings'),
    ('manage_billing', 'Billing', 'View subscription tier, inspect quota consumption, initiate upgrades'),
    ('manage_gdpr', 'Compliance', 'Submit and verify GDPR/CCPA subject erasure requests and download compliance certificates'),
    ('view_audit_logs', 'Compliance', 'Query and export audit_logs and mcp_audit_logs'),
    ('mcp_read', 'MCP Scope', 'External MCP scope: list spaces, query metrics, run impact analysis, search observations, fetch cited quotes'),
    ('mcp_act', 'MCP Scope', 'External MCP scope: create Jira/Linear tickets, trigger digest workflows, save report artifacts')
ON CONFLICT (slug) DO NOTHING;

-- =============================================================================
-- 2. Seed 4 Built-In System Roles (owner, admin, editor, viewer) & Matrix
-- =============================================================================
INSERT INTO public.roles (organization_id, slug, name, description, is_system) VALUES
    (NULL, 'owner', 'Owner', 'Full organization control including billing, security, governance, and curation', TRUE),
    (NULL, 'admin', 'Admin', 'Full operational, security, taxonomy, integration, and curation administration', TRUE),
    (NULL, 'editor', 'Editor', 'Analyze CX data, build reports/dashboards/workflows, and edit Observations', TRUE),
    (NULL, 'viewer', 'Viewer', 'Read-only access to feedback, analytics, stories, and Lyra Agent insights', TRUE)
ON CONFLICT (organization_id, slug) DO NOTHING;

-- Owner: all 19 user-facing permissions (mcp_read/mcp_act are scoped per API key/OAuth token)
INSERT INTO public.role_permissions (role_id, permission_slug)
SELECT r.id, p.slug
FROM public.roles r
CROSS JOIN public.permissions p
WHERE r.organization_id IS NULL
  AND r.slug = 'owner'
  AND p.slug NOT IN ('mcp_read', 'mcp_act')
ON CONFLICT DO NOTHING;

-- Admin: all user-facing permissions except manage_billing (view_pii opt-in included per matrix)
INSERT INTO public.role_permissions (role_id, permission_slug)
SELECT r.id, p.slug
FROM public.roles r
CROSS JOIN public.permissions p
WHERE r.organization_id IS NULL
  AND r.slug = 'admin'
  AND p.slug NOT IN ('manage_billing', 'mcp_read', 'mcp_act')
ON CONFLICT DO NOTHING;

-- Editor: view_feedback, view_analytics, edit_observations, manage_reports, export_data, use_lyra_agent, manage_workflows
INSERT INTO public.role_permissions (role_id, permission_slug)
SELECT r.id, p.slug
FROM public.roles r
JOIN public.permissions p ON p.slug IN (
    'view_feedback', 'view_analytics', 'edit_observations',
    'manage_reports', 'export_data', 'use_lyra_agent', 'manage_workflows'
)
WHERE r.organization_id IS NULL AND r.slug = 'editor'
ON CONFLICT DO NOTHING;

-- Viewer: view_feedback, view_analytics, use_lyra_agent
INSERT INTO public.role_permissions (role_id, permission_slug)
SELECT r.id, p.slug
FROM public.roles r
JOIN public.permissions p ON p.slug IN (
    'view_feedback', 'view_analytics', 'use_lyra_agent'
)
WHERE r.organization_id IS NULL AND r.slug = 'viewer'
ON CONFLICT DO NOTHING;

-- =============================================================================
-- 3. Seed Universal Pre-Built Taxonomy (1 Version, 12 Categories, 85 Themes)
-- =============================================================================
INSERT INTO public.taxonomy_versions (
    organization_id, version_tag, is_universal, is_active, embedding_model, absa_model_identifier
) VALUES (
    NULL, 'universal-v1.0', TRUE, TRUE, 'BAAI/bge-m3', 'lyra-hybrid-absa-v1'
)
ON CONFLICT (organization_id, version_tag) DO NOTHING;

DO $$
DECLARE
    v_id UUID;
    c_id UUID;
BEGIN
    SELECT id INTO v_id
    FROM public.taxonomy_versions
    WHERE organization_id IS NULL AND version_tag = 'universal-v1.0';

    -- 12 Universal Categories
    INSERT INTO public.categories (organization_id, taxonomy_version_id, name, description, display_order) VALUES
        (NULL, v_id, 'Product Quality & Core Experience', 'Core product reliability, craftsmanship, performance, and overall value', 1),
        (NULL, v_id, 'Delivery & Fulfillment', 'Shipping speed, carrier reliability, order tracking, and packaging', 2),
        (NULL, v_id, 'Customer Support & Service', 'Agent responsiveness, helpfulness, resolution speed, and support channels', 3),
        (NULL, v_id, 'Pricing, Billing & Value', 'Pricing fairness, invoices, subscriptions, discounts, and billing accuracy', 4),
        (NULL, v_id, 'Checkout & Payments', 'Payment methods, cart experience, failed transactions, and promo codes', 5),
        (NULL, v_id, 'Returns, Refunds & Exchanges', 'Return policy clarity, refund speed, exchange workflow, and warranty claims', 6),
        (NULL, v_id, 'Mobile App & Web UX', 'Navigation, speed, crashes, search usability, and responsive layout', 7),
        (NULL, v_id, 'Account, Security & Privacy', 'Authentication, SSO/MFA, account recovery, fraud controls, and privacy trust', 8),
        (NULL, v_id, 'Onboarding & Documentation', 'Setup ease, tutorials, self-service help docs, and learning curve', 9),
        (NULL, v_id, 'Integrations & Ecosystem', 'Third-party connectors, APIs, webhooks, exports, and data syncing', 10),
        (NULL, v_id, 'Communications & Brand Trust', 'Notifications, marketing relevance, transparency, and brand reputation', 11),
        (NULL, v_id, 'Feature Requests & Roadmap', 'Requested capabilities, missing workflows, and enhancement suggestions', 12)
    ON CONFLICT DO NOTHING;

    -- Category 1: Product Quality & Core Experience (8 themes)
    SELECT id INTO c_id FROM public.categories WHERE taxonomy_version_id = v_id AND name = 'Product Quality & Core Experience';
    INSERT INTO public.themes (organization_id, taxonomy_version_id, category_id, name, description) VALUES
        (NULL, v_id, c_id, 'Build & Material Quality', 'Durability, materials, finish, and overall product craftsmanship'),
        (NULL, v_id, c_id, 'Sizing & Fit Accuracy', 'Product dimensions, garment sizing consistency, and fit expectations'),
        (NULL, v_id, c_id, 'Product Reliability & Defects', 'Broken items, hardware defects, malfunctions, or premature wear'),
        (NULL, v_id, c_id, 'Feature Completeness', 'Breadth and usefulness of core product capabilities'),
        (NULL, v_id, c_id, 'Performance & Speed', 'Runtime speed, responsiveness, latency, and throughput'),
        (NULL, v_id, c_id, 'Design & Aesthetics', 'Visual polish, ergonomics, and overall look and feel'),
        (NULL, v_id, c_id, 'Inventory & Stock Availability', 'Out-of-stock items, backorders, and catalog selection'),
        (NULL, v_id, c_id, 'Product Description Accuracy', 'Alignment between listing photos/specs and delivered product')
    ON CONFLICT DO NOTHING;

    -- Category 2: Delivery & Fulfillment (7 themes)
    SELECT id INTO c_id FROM public.categories WHERE taxonomy_version_id = v_id AND name = 'Delivery & Fulfillment';
    INSERT INTO public.themes (organization_id, taxonomy_version_id, category_id, name, description) VALUES
        (NULL, v_id, c_id, 'Shipping Speed & Delays', 'Transit duration, late arrivals, and delivery promise accuracy'),
        (NULL, v_id, c_id, 'Order Tracking Visibility', 'Tracking link updates, live status notifications, and ETA clarity'),
        (NULL, v_id, c_id, 'Packaging Condition', 'Damaged boxes, protective padding, and sustainable packaging'),
        (NULL, v_id, c_id, 'Order Accuracy & Missing Items', 'Wrong item shipped, missing components, or quantity errors'),
        (NULL, v_id, c_id, 'Carrier & Courier Experience', 'Driver professionalism, drop-off placement, and delivery attempts'),
        (NULL, v_id, c_id, 'Shipping Costs & Thresholds', 'Delivery fees, express shipping cost, and free-shipping minimums'),
        (NULL, v_id, c_id, 'International & Customs Delivery', 'Cross-border duties, customs delays, and regional shipping coverage')
    ON CONFLICT DO NOTHING;

    -- Category 3: Customer Support & Service (8 themes)
    SELECT id INTO c_id FROM public.categories WHERE taxonomy_version_id = v_id AND name = 'Customer Support & Service';
    INSERT INTO public.themes (organization_id, taxonomy_version_id, category_id, name, description) VALUES
        (NULL, v_id, c_id, 'Response Wait Time', 'Queue times, first-response SLA, and slow ticket replies'),
        (NULL, v_id, c_id, 'Agent Helpfulness & Empathy', 'Courtesy, attentiveness, tone, and willingness to assist'),
        (NULL, v_id, c_id, 'Agent Product Knowledge', 'Technical competence, accuracy of answers, and troubleshooting skill'),
        (NULL, v_id, c_id, 'First-Contact Resolution', 'Solving issues completely without repeated follow-ups or transfers'),
        (NULL, v_id, c_id, 'Chatbot & Self-Service Automation', 'Automated bot helpfulness, loop frustration, and human handoff'),
        (NULL, v_id, c_id, 'Escalation & Supervisor Handling', 'Complex issue ownership, manager callbacks, and SLA follow-through'),
        (NULL, v_id, c_id, 'Support Channel Availability', 'Availability of live chat, phone support, and operating hours'),
        (NULL, v_id, c_id, 'Account Manager & CSM Support', 'Proactive B2B guidance, QBRs, and dedicated relationship support')
    ON CONFLICT DO NOTHING;

    -- Category 4: Pricing, Billing & Value (7 themes)
    SELECT id INTO c_id FROM public.categories WHERE taxonomy_version_id = v_id AND name = 'Pricing, Billing & Value';
    INSERT INTO public.themes (organization_id, taxonomy_version_id, category_id, name, description) VALUES
        (NULL, v_id, c_id, 'Value for Money', 'Perceived ROI and quality relative to total price paid'),
        (NULL, v_id, c_id, 'Subscription & Plan Pricing', 'Tier costs, seat pricing, price increases, and plan limits'),
        (NULL, v_id, c_id, 'Unexpected Fees & Hidden Charges', 'Surprise surcharges, overage fees, or unclear renewal charges'),
        (NULL, v_id, c_id, 'Billing & Invoice Accuracy', 'Double charges, incorrect tax/VAT, and invoice formatting'),
        (NULL, v_id, c_id, 'Cancellation & Downgrade Friction', 'Difficulty cancelling subscriptions, pause options, and retention dark patterns'),
        (NULL, v_id, c_id, 'Discounts, Loyalty & Rewards', 'Loyalty points, referral credits, and promotional value'),
        (NULL, v_id, c_id, 'Contract & Renewal Transparency', 'Auto-renewal notices, annual commitment terms, and enterprise quoting')
    ON CONFLICT DO NOTHING;

    -- Category 5: Checkout & Payments (7 themes)
    SELECT id INTO c_id FROM public.categories WHERE taxonomy_version_id = v_id AND name = 'Checkout & Payments';
    INSERT INTO public.themes (organization_id, taxonomy_version_id, category_id, name, description) VALUES
        (NULL, v_id, c_id, 'Checkout Flow Simplicity', 'Number of steps, guest checkout, and address autofill ease'),
        (NULL, v_id, c_id, 'Payment Failures & Declines', 'Card rejections, 3DS verification errors, and payment timeouts'),
        (NULL, v_id, c_id, 'Digital Wallets & Payment Options', 'Apple Pay, Google Pay, PayPal, BNPL, and local bank methods'),
        (NULL, v_id, c_id, 'Promo Code & Gift Card Redemption', 'Coupon validation errors, stacking rules, and voucher application'),
        (NULL, v_id, c_id, 'Shopping Cart Reliability', 'Items disappearing from cart, stale totals, or session resets'),
        (NULL, v_id, c_id, 'Currency & Tax Calculation', 'Multi-currency display, FX rates, and checkout tax accuracy'),
        (NULL, v_id, c_id, 'Order Confirmation & Receipts', 'Immediate confirmation emails, downloadable receipts, and order lookup')
    ON CONFLICT DO NOTHING;

    -- Category 6: Returns, Refunds & Exchanges (6 themes)
    SELECT id INTO c_id FROM public.categories WHERE taxonomy_version_id = v_id AND name = 'Returns, Refunds & Exchanges';
    INSERT INTO public.themes (organization_id, taxonomy_version_id, category_id, name, description) VALUES
        (NULL, v_id, c_id, 'Return Policy Flexibility', 'Return window length, restocking fees, and eligibility fairness'),
        (NULL, v_id, c_id, 'Return Label & Drop-Off Ease', 'Self-service return portal, printable/QR labels, and pickup convenience'),
        (NULL, v_id, c_id, 'Refund Processing Speed', 'Time taken for refunded funds or store credit to arrive'),
        (NULL, v_id, c_id, 'Exchange & Replacement Experience', 'Swapping sizes/colors or receiving prompt defective replacements'),
        (NULL, v_id, c_id, 'Warranty & Repair Service', 'Claim approval, repair turnaround time, and coverage clarity'),
        (NULL, v_id, c_id, 'Dispute & Chargeback Handling', 'Resolution of unauthorized transactions or unresolved refund claims')
    ON CONFLICT DO NOTHING;

    -- Category 7: Mobile App & Web UX (8 themes)
    SELECT id INTO c_id FROM public.categories WHERE taxonomy_version_id = v_id AND name = 'Mobile App & Web UX';
    INSERT INTO public.themes (organization_id, taxonomy_version_id, category_id, name, description) VALUES
        (NULL, v_id, c_id, 'App Crashes & Freezes', 'Unexpected app exits, frozen screens, and memory instability'),
        (NULL, v_id, c_id, 'Page Load & App Latency', 'Slow rendering, infinite spinners, and sluggish transitions'),
        (NULL, v_id, c_id, 'Navigation & Information Architecture', 'Menu clarity, discoverability of features, and intuitive layout'),
        (NULL, v_id, c_id, 'Search & Filtering Relevance', 'Search result accuracy, typo tolerance, and facet filter controls'),
        (NULL, v_id, c_id, 'Mobile Responsiveness & Layout Bugs', 'Broken buttons, clipped text, and cross-browser/device rendering glitches'),
        (NULL, v_id, c_id, 'Software Updates & Regressions', 'Issues introduced after new app releases or forced upgrades'),
        (NULL, v_id, c_id, 'Offline Mode & Sync Reliability', 'Handling weak connectivity, unsaved drafts, and state sync'),
        (NULL, v_id, c_id, 'Accessibility & Readability', 'Font legibility, dark mode, screen-reader and keyboard support')
    ON CONFLICT DO NOTHING;

    -- Category 8: Account, Security & Privacy (7 themes)
    SELECT id INTO c_id FROM public.categories WHERE taxonomy_version_id = v_id AND name = 'Account, Security & Privacy';
    INSERT INTO public.themes (organization_id, taxonomy_version_id, category_id, name, description) VALUES
        (NULL, v_id, c_id, 'Login & Authentication Friction', 'Password resets, session timeouts, magic links, and login loops'),
        (NULL, v_id, c_id, 'SSO & Enterprise Identity', 'SAML/OIDC/Okta integration, SCIM provisioning, and domain routing'),
        (NULL, v_id, c_id, '2FA & MFA Usability', 'TOTP codes, SMS OTP delivery delays, and recovery codes'),
        (NULL, v_id, c_id, 'Identity Verification & KYC', 'Document upload failures, verification wait times, and false lockouts'),
        (NULL, v_id, c_id, 'Account Suspension & Fraud Blocks', 'Unexpected account freezes, false-positive fraud flags, and appeals'),
        (NULL, v_id, c_id, 'Data Privacy & Compliance Trust', 'PII protection, GDPR/CCPA erasure responsiveness, and consent controls'),
        (NULL, v_id, c_id, 'Role Permissions & Access Controls', 'Team RBAC granularity, workspace scoping, and audit visibility')
    ON CONFLICT DO NOTHING;

    -- Category 9: Onboarding & Documentation (6 themes)
    SELECT id INTO c_id FROM public.categories WHERE taxonomy_version_id = v_id AND name = 'Onboarding & Documentation';
    INSERT INTO public.themes (organization_id, taxonomy_version_id, category_id, name, description) VALUES
        (NULL, v_id, c_id, 'Sign-Up & Initial Setup Ease', 'Getting started flow, time-to-first-value, and configuration simplicity'),
        (NULL, v_id, c_id, 'Help Center & Documentation Quality', 'Clarity, freshness, and completeness of guides and tutorials'),
        (NULL, v_id, c_id, 'Learning Curve & Complexity', 'Ease of mastering workflows for new or non-technical users'),
        (NULL, v_id, c_id, 'Data Import & Migration Onboarding', 'Uploading historical CSV/JSON datasets and migrating from legacy tools'),
        (NULL, v_id, c_id, 'Training, Webinars & Walkthroughs', 'In-app tooltips, video walkthroughs, and implementation training'),
        (NULL, v_id, c_id, 'Template & Preset Availability', 'Out-of-the-box dashboards, reports, and industry starter templates')
    ON CONFLICT DO NOTHING;

    -- Category 10: Integrations & Ecosystem (7 themes)
    SELECT id INTO c_id FROM public.categories WHERE taxonomy_version_id = v_id AND name = 'Integrations & Ecosystem';
    INSERT INTO public.themes (organization_id, taxonomy_version_id, category_id, name, description) VALUES
        (NULL, v_id, c_id, 'Native Connector Reliability', 'Sync stability, OAuth token refresh, and missing records across channels'),
        (NULL, v_id, c_id, 'API Quality & Developer Docs', 'REST/GraphQL endpoint design, rate limits, SDKs, and API error clarity'),
        (NULL, v_id, c_id, 'Webhooks & Real-Time Events', 'Webhook delivery reliability, payload schemas, and signature verification'),
        (NULL, v_id, c_id, 'CRM & Warehouse Data Enrichment', 'Syncing customer attributes from Salesforce, HubSpot, Stripe, or Segment'),
        (NULL, v_id, c_id, 'Reporting, Analytics & Exports', 'Dashboard flexibility, custom metrics, CSV/PDF exports, and BI links'),
        (NULL, v_id, c_id, 'Workflow & Notification Integrations', 'Slack, Microsoft Teams, Jira, Linear, and email automation routing'),
        (NULL, v_id, c_id, 'AI & MCP Ecosystem Compatibility', 'Connecting structured insights into external AI assistants and copilots')
    ON CONFLICT DO NOTHING;

    -- Category 11: Communications & Brand Trust (7 themes)
    SELECT id INTO c_id FROM public.categories WHERE taxonomy_version_id = v_id AND name = 'Communications & Brand Trust';
    INSERT INTO public.themes (organization_id, taxonomy_version_id, category_id, name, description) VALUES
        (NULL, v_id, c_id, 'Transactional Notifications & Alerts', 'Timeliness and accuracy of order, status, and account alerts'),
        (NULL, v_id, c_id, 'Marketing Frequency & Unsubscribe', 'Excessive promotional emails/push notifications and preference controls'),
        (NULL, v_id, c_id, 'Outage & Incident Communication', 'Status page transparency, proactive downtime updates, and postmortems'),
        (NULL, v_id, c_id, 'Brand Reputation & Trustworthiness', 'Overall brand integrity, honesty, and likelihood to recommend'),
        (NULL, v_id, c_id, 'Sustainability & Ethical Practices', 'Eco-friendly initiatives, ethical sourcing, and corporate responsibility'),
        (NULL, v_id, c_id, 'Localization & Multilingual Quality', 'Accuracy of localized UI copy, regional formats, and translated support'),
        (NULL, v_id, c_id, 'Community & Peer Engagement', 'User forums, customer advisory boards, and peer support quality')
    ON CONFLICT DO NOTHING;

    -- Category 12: Feature Requests & Roadmap (7 themes, flagged is_feature_request_theme = TRUE)
    SELECT id INTO c_id FROM public.categories WHERE taxonomy_version_id = v_id AND name = 'Feature Requests & Roadmap';
    INSERT INTO public.themes (organization_id, taxonomy_version_id, category_id, name, description, is_feature_request_theme) VALUES
        (NULL, v_id, c_id, 'New Product Capability Request', 'Explicit requests for net-new product features or modules', TRUE),
        (NULL, v_id, c_id, 'UX & Workflow Enhancement Request', 'Suggestions to streamline existing screens, shortcuts, or bulk actions', TRUE),
        (NULL, v_id, c_id, 'New Integration or Channel Request', 'Requests to add new third-party connectors or data sources', TRUE),
        (NULL, v_id, c_id, 'Reporting & Visualization Request', 'Requests for additional chart types, custom metrics, or scheduled exports', TRUE),
        (NULL, v_id, c_id, 'Customization & White-Label Request', 'Requests for custom branding, custom fields, or bespoke taxonomy controls', TRUE),
        (NULL, v_id, c_id, 'Mobile & Cross-Platform Request', 'Requests for native mobile features, widgets, or platform parity', TRUE),
        (NULL, v_id, c_id, 'Automation & AI Capability Request', 'Requests for smarter alerts, autonomous digests, or agentic workflows', TRUE)
    ON CONFLICT DO NOTHING;
END $$;

-- =============================================================================
-- 4. Seed Initial Global AI Model Prompt Registry Entries (ISO 42001 Governance)
-- =============================================================================
INSERT INTO public.ai_model_prompts (organization_id, prompt_key, version, model_identifier, template_hash, is_active) VALUES
    (NULL, 'absa_classifier', 1, 'gemini', encode(digest('absa_classifier:v1', 'sha256'), 'hex'), TRUE),
    (NULL, 'observation_namer', 1, 'gemini', encode(digest('observation_namer:v1', 'sha256'), 'hex'), TRUE),
    (NULL, 'story_top_issues', 1, 'gemini', encode(digest('story_top_issues:v1', 'sha256'), 'hex'), TRUE),
    (NULL, 'story_top_praises', 1, 'gemini', encode(digest('story_top_praises:v1', 'sha256'), 'hex'), TRUE),
    (NULL, 'story_growing_issues', 1, 'gemini', encode(digest('story_growing_issues:v1', 'sha256'), 'hex'), TRUE),
    (NULL, 'story_feature_requests', 1, 'gemini', encode(digest('story_feature_requests:v1', 'sha256'), 'hex'), TRUE),
    (NULL, 'lyra_agent_planner', 1, 'gemini', encode(digest('lyra_agent_planner:v1', 'sha256'), 'hex'), TRUE),
    (NULL, 'lyra_agent_synthesizer', 1, 'gemini', encode(digest('lyra_agent_synthesizer:v1', 'sha256'), 'hex'), TRUE)
ON CONFLICT (organization_id, prompt_key, version) DO NOTHING;

-- =============================================================================
-- 5. All 10 pg_cron Schedules (Guarded cleanly if cron extension is unavailable)
-- =============================================================================
DO $$
DECLARE
    job_rec RECORD;
BEGIN
    IF EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'cron') THEN
        -- Helper loop to unschedule existing named jobs for 100% idempotency
        FOR job_rec IN
            SELECT jobid FROM cron.job WHERE jobname IN (
                'reap_stale_job_leases',
                'schedule_connector_polls',
                'incremental_rollup_refresh',
                'hourly_anomaly_scan',
                'dispatch_scheduled_workflows',
                'weekly_proactive_stories',
                'quarterly_feature_stories',
                'monthly_quota_rollover',
                'nightly_vector_reconcile',
                'monthly_partition_provision'
            )
        LOOP
            PERFORM cron.unschedule(job_rec.jobid);
        END LOOP;

        -- 1. Reclaim expired job_queue leases / move exhausted jobs to dead-letter queue
        PERFORM cron.schedule(
            'reap_stale_job_leases',
            '* * * * *',
            $cron1$
            WITH expired AS (
                SELECT * FROM public.job_queue
                WHERE status = 'running' AND lease_expires_at < NOW()
                FOR UPDATE SKIP LOCKED
            ),
            to_dlq AS (
                INSERT INTO public.job_dead_letters (original_job_id, organization_id, queue_name, job_type, payload, attempts, final_error)
                SELECT id, organization_id, queue_name, job_type, payload, attempts, COALESCE(last_error, 'Lease expired after max_attempts')
                FROM expired WHERE attempts >= max_attempts
                RETURNING original_job_id
            ),
            mark_dlq AS (
                UPDATE public.job_queue SET status = 'dead_letter', updated_at = NOW()
                WHERE id IN (SELECT original_job_id FROM to_dlq)
            )
            UPDATE public.job_queue
            SET status = 'pending',
                locked_by = NULL,
                locked_at = NULL,
                lease_expires_at = NULL,
                run_after = NOW() + (LEAST(3600, FLOOR(random() * 15 * POWER(2, attempts)))::TEXT || ' seconds')::INTERVAL,
                updated_at = NOW()
            WHERE id IN (SELECT id FROM expired WHERE attempts < max_attempts);
            $cron1$
        );

        -- 2. Enqueue due connector poll syncs every 5 minutes
        PERFORM cron.schedule(
            'schedule_connector_polls',
            '*/5 * * * *',
            $cron2$
            INSERT INTO public.job_queue (organization_id, queue_name, job_type, idempotency_key, payload, priority)
            SELECT i.organization_id, 'ingestion', 'connector_poll_sync',
                   'poll:' || i.id::TEXT,
                   jsonb_build_object('integration_id', i.id, 'data_source_id', i.data_source_id),
                   60
            FROM public.integrations i
            JOIN public.data_sources ds ON ds.id = i.data_source_id
            WHERE ds.is_active = TRUE
              AND i.health_status IN ('healthy', 'degraded')
              AND i.next_sync_at IS NOT NULL
              AND i.next_sync_at <= NOW()
            ON CONFLICT DO NOTHING;
            $cron2$
        );

        -- 3. Incremental daily rollup refresh every 10 minutes
        PERFORM cron.schedule(
            'incremental_rollup_refresh',
            '*/10 * * * *',
            $cron3$
            INSERT INTO public.job_queue (organization_id, queue_name, job_type, idempotency_key, payload, priority)
            SELECT o.id, 'analytics', 'refresh_daily_rollups',
                   'rollup:' || o.id::TEXT,
                   jsonb_build_object('organization_id', o.id),
                   50
            FROM public.organizations o
            ON CONFLICT DO NOTHING;
            $cron3$
        );

        -- 4. Hourly anomaly scan across Enterprise orgs
        PERFORM cron.schedule(
            'hourly_anomaly_scan',
            '15 * * * *',
            $cron4$
            INSERT INTO public.job_queue (organization_id, queue_name, job_type, idempotency_key, payload, priority)
            SELECT ps.organization_id, 'analytics', 'detect_anomalies',
                   'anomaly:' || ps.organization_id::TEXT || ':' || to_char(NOW() AT TIME ZONE 'UTC', 'YYYYMMDDHH24'),
                   jsonb_build_object('organization_id', ps.organization_id),
                   55
            FROM public.plan_subscriptions ps
            WHERE ps.plan_tier = 'enterprise'
            ON CONFLICT DO NOTHING;
            $cron4$
        );

        -- 5. Dispatch scheduled digest workflows every 5 minutes
        PERFORM cron.schedule(
            'dispatch_scheduled_workflows',
            '*/5 * * * *',
            $cron5$
            INSERT INTO public.job_queue (organization_id, queue_name, job_type, idempotency_key, payload, priority)
            SELECT w.organization_id, 'workflows', 'send_digest',
                   'digest:' || w.id::TEXT || ':' || to_char(w.next_run_at AT TIME ZONE 'UTC', 'YYYYMMDDHH24MI'),
                   jsonb_build_object('workflow_id', w.id),
                   65
            FROM public.workflows w
            WHERE w.is_enabled = TRUE
              AND w.trigger_type = 'scheduled_digest'
              AND w.next_run_at IS NOT NULL
              AND w.next_run_at <= NOW()
            ON CONFLICT DO NOTHING;
            $cron5$
        );

        -- 6. Weekly Proactive Insights Stories (Monday 04:00 UTC)
        PERFORM cron.schedule(
            'weekly_proactive_stories',
            '0 4 * * 1',
            $cron6$
            INSERT INTO public.job_queue (organization_id, queue_name, job_type, idempotency_key, payload, priority)
            SELECT s.organization_id, 'analytics', 'generate_proactive_story',
                   'weekly_stories:' || s.id::TEXT || ':' || to_char(CURRENT_DATE, 'IYYYIW'),
                   jsonb_build_object('space_id', s.id, 'story_types', jsonb_build_array('top_issues', 'top_praises', 'growing_issues')),
                   70
            FROM public.spaces s
            JOIN public.plan_subscriptions ps ON ps.organization_id = s.organization_id
            WHERE ps.plan_tier = 'enterprise'
              AND s.archived_at IS NULL
              AND s.proactive_insights_enabled = TRUE
            ON CONFLICT DO NOTHING;
            $cron6$
        );

        -- 7. Quarterly Feature Request Stories (1st of Jan/Apr/Jul/Oct at 05:00 UTC)
        PERFORM cron.schedule(
            'quarterly_feature_stories',
            '0 5 1 1,4,7,10 *',
            $cron7$
            INSERT INTO public.job_queue (organization_id, queue_name, job_type, idempotency_key, payload, priority)
            SELECT s.organization_id, 'analytics', 'generate_proactive_story',
                   'quarterly_stories:' || s.id::TEXT || ':' || to_char(CURRENT_DATE, 'YYYYQ'),
                   jsonb_build_object('space_id', s.id, 'story_types', jsonb_build_array('feature_requests')),
                   70
            FROM public.spaces s
            JOIN public.plan_subscriptions ps ON ps.organization_id = s.organization_id
            WHERE ps.plan_tier = 'enterprise'
              AND s.archived_at IS NULL
              AND s.proactive_insights_enabled = TRUE
            ON CONFLICT DO NOTHING;
            $cron7$
        );

        -- 8. Monthly Quota Rollover (1st of every month at 00:00 UTC)
        PERFORM cron.schedule(
            'monthly_quota_rollover',
            '0 0 1 * *',
            $cron8$
            INSERT INTO public.usage_quotas (organization_id, period_month, monthly_limit, status)
            SELECT ps.organization_id, date_trunc('month', NOW() AT TIME ZONE 'UTC')::DATE, ps.monthly_feedback_limit, 'active'
            FROM public.plan_subscriptions ps
            ON CONFLICT (organization_id, period_month) DO NOTHING;
            $cron8$
        );

        -- 9. Nightly Vector Store Reconciliation & Snapshot (02:00 UTC)
        PERFORM cron.schedule(
            'nightly_vector_reconcile',
            '0 2 * * *',
            $cron9$
            INSERT INTO public.job_queue (organization_id, queue_name, job_type, idempotency_key, payload, priority)
            VALUES (NULL, 'nlp_pipeline', 'reconcile_vector_store', 'reconcile:' || to_char(CURRENT_DATE, 'YYYYMMDD'), '{}'::jsonb, 40)
            ON CONFLICT DO NOTHING;
            $cron9$
        );

        -- 10. Monthly Partition Provisioning (25th of every month at 03:00 UTC)
        PERFORM cron.schedule(
            'monthly_partition_provision',
            '0 3 25 * *',
            $cron10$
            SELECT public.ensure_monthly_partitions(NOW() + INTERVAL '1 month');
            SELECT public.ensure_monthly_partitions(NOW() + INTERVAL '2 months');
            DELETE FROM public.rate_limit_counters WHERE expires_at < NOW();
            $cron10$
        );
    END IF;
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'pg_cron scheduling skipped: %', SQLERRM;
END $$;
