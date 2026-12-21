# React Frontend Architecture & UI/UX Specification (`UI_UX_Specs.md`)

> **Document Scope:** Complete frontend engineering architecture, routing & RBAC/tier guard matrix, state management & Supabase Realtime synchronization, design system tokens, and pixel-clear functional interaction specifications for all 9 core application screens plus external read-only share views.
>
> **Frontend Stack Lock:** React 18+, TypeScript 5+ (strict mode), Vite, TailwindCSS, React Router v6, TanStack Query v5, Zustand, Apache ECharts (`echarts`), TanStack Table v8, `react-grid-layout`, Lucide React, `@supabase/supabase-js`.
>
> **Cross-References:** [features.md](./features.md) | [Architecture.md](./Architecture.md) | [API_Contract.md](./API_Contract.md) | [AI_ML_Pipeline.md](./AI_ML_Pipeline.md) | [Verification_Audit_QA.md](./Verification_Audit_QA.md)

---

## 1. Application Sitemap, Routing & Access Guard Matrix

Every authenticated route wraps inside `<AppShell>` (collapsible left navigation rail + global Space Switcher + Quota Banner + Realtime Toast Host). Route guards execute in exact order: `AuthGuard` -> `MfaEnforcementGuard` -> `PermissionGuard` -> `EntitlementGate` (renders blurred interactive preview + **Upgrade to Enterprise** CTA rather than a broken 403 page when a Free-tier user navigates to an Enterprise screen).

| Route Path | Screen / View | Required Permission | Required Plan Entitlement | Free Tier Behavior |
| :--- | :--- | :--- | :--- | :--- |
| `/login`, `/signup`, `/sso/callback`, `/mfa/enroll` | Authentication & MFA Flows | Public | Any | Full access (SSO callback Enterprise only) |
| `/shared/:token` | External Read-Only Share View | Public (`X-Share-Token`) | Creator org: `external_share` | Renders shared Dashboard/Report/Artifact (strictly PII-stripped, read-only) |
| `/` -> `/insights` | **1. Proactive Insights Homepage** | `view_analytics` | `proactive_stories` | Renders static sample preview overlay + Upgrade CTA + quick links to Explorer & Dashboards |
| `/lyra` & `/lyra/:conversationId` | **2. Lyra Agent Workspace** | `use_lyra_agent` | `lyra_agent` | Locked interactive showcase preview + Upgrade CTA |
| `/feedback` | **3. Feedback Explorer** | `view_feedback` | Any (`semantic_search` / `lyra_agent` for AI extras) | Full keyword explorer; Semantic toggle & Instant AI Summary show Enterprise lock tooltip |
| `/analytics` & `/analytics/impact` | **4. Analytics & Impact Analysis Studio** | `view_analytics` | Impact tab: `impact_analysis` | Core metrics & trends unlocked (90d lookback); Impact tab shows blurred diverging chart + Upgrade CTA |
| `/dashboards`, `/dashboards/:id`, `/reports`, `/reports/new`, `/reports/:id` | **5. Dashboards & Reports** | `view_analytics` (edit: `manage_reports`) | Any (`external_share`, `pdf_export` Ent) | Max 1 dashboard (6 widgets), max 3 saved reports, CSV <= 1,000 rows |
| `/taxonomy`, `/observations`, `/observations/:id` | **6. Taxonomy & Observations Manager** | `view_feedback` (edits: `manage_themes`, `edit_observations`, `manage_observations`) | Custom themes & curation: `enterprise` | Read-only Universal Taxonomy + 90d read-only Observations; Edit/Merge buttons show lock tooltip |
| `/workflows`, `/anomalies` | **7. Workflows, Alerts & Anomaly Center** | `view_analytics` / `manage_workflows` | `anomalies` / `workflows` | Locked preview + Upgrade CTA |
| `/integrations`, `/integrations/catalog`, `/integrations/csv-upload` | **8. Data Sources & Integrations Hub** | `manage_integrations` | Free: max 1 source + CSV | Enforces 1 active source cap; Social/Voice/CRM/API/Webhook cards show Enterprise badge |
| `/admin/general`, `/admin/members`, `/admin/roles`, `/admin/spaces`, `/admin/security`, `/admin/api-keys`, `/admin/billing`, `/admin/gdpr`, `/admin/audit`, `/admin/governance` | **9. Admin, Security & Billing Console** | Domain-specific (`manage_users`, `manage_roles`, `manage_spaces`, `manage_api_keys`, `manage_billing`, `manage_gdpr`, `view_audit_logs`) | SSO/Custom Roles/Spaces/API/GDPR/Gov: `enterprise` | Billing & Usage Meter + 20-seat member list + 7-day auth log available; Enterprise tabs gated |

---

## 2. Frontend Architecture, Component Hierarchy & State Management

### 2.1 Layered Component Architecture
```text
src/
├── app/                   # Providers (QueryClient, SupabaseAuth, Router, RealtimeSubscriber)
├── stores/                # Zustand slices (spaceStore, filterStore, drawerStore, quotaStore)
├── api/                   # Typed OpenAPI/Pydantic HTTP client + SSE EventSource/Fetch stream parser
├── components/
│   ├── layout/            # AppShell, SidebarNav, SpaceSelector, QuotaBanner, UpgradeGateModal
│   ├── filters/           # UnifiedFilterBar, BooleanQueryEditor, DateRangePicker, AttributeFacetPopover
│   ├── charts/            # EChartsWrapper, DivergingImpactChart, TrendLineChart, SentimentBar, KpiScorecard
│   ├── feedback/          # FeedbackCard, HighlightedTextSpan, ObservationSlideOver, InstantSummaryDrawer
│   └── curation/          # MergeObservationsModal, ThemeRuleEditor, CsvColumnMapper
└── pages/                 # 9 Core Feature Modules + PublicSharedPage + AuthPages
```

### 2.2 State Separation Contract
- **Server State (TanStack Query v5):** All REST API data uses deterministic composite cache keys scoped by `activeOrgId` and `activeSpaceId` so switching organizations or Spaces NEVER flashes stale cross-tenant data:
  - `['metrics', orgId, spaceId, canonicalFilterHash, compareMode]` (`staleTime: 60_000`)
  - `['impact', orgId, spaceId, targetMetric, canonicalFilterHash]` (`staleTime: 60_000`)
  - `['feedback', orgId, spaceId, canonicalFilterHash, sort]` (`useInfiniteQuery` cursor pagination)
  - `['stories', orgId, spaceId, storyType]` (`staleTime: 300_000`)
  - `['taxonomy', orgId, activeVersionId]` (`staleTime: 600_000`)
- **Client UI State (Zustand):**
  - `useWorkspaceStore`: `activeOrgId`, `activeSpaceId`, `sidebarCollapsed`, `activePermissions: Set<string>`, `entitlements: Record<string, boolean>`.
  - `useFilterStore`: holds canonical `FilterDSL` synced bidirectionally to URL search parameters (`?f=<base64url_json>`) so every filtered view is instantly bookmarkable and shareable internally.
  - `useInspectorStore`: `activeObservationId`, `activeFeedbackId`, `instantSummaryOpen` for global slide-over inspection from ANY screen (Homepage Stories, Lyra Agent citations, Impact bars, or Feedback Explorer).

### 2.3 Supabase Realtime Subscriptions
Mounted once in `<RealtimeSubscriber>` scoped to `organization_id=eq.${activeOrgId}`:
1. `connector_sync_runs` (`UPDATE`): live progress bar & completion toast on CSV imports and connector syncs; invalidates `['feedback']` and `['metrics']`.
2. `export_jobs` (`UPDATE`): triggers download-ready notification toast with 1-click signed download link when CSV/PDF export completes.
3. `anomalies` (`INSERT`): increments badge on Anomaly Center nav item and pushes live alert toast for `high`/`critical` anomalies.
4. `proactive_stories` (`INSERT`): refreshes Homepage Story cards immediately on weekly/quarterly publication.
5. `usage_quotas` (`UPDATE`): immediately updates Quota Meter and triggers persistent top red banner if Free tier hits `status = 'halted'` (`1,000/1,000`).

---

## 3. Visual Design System & Accessibility Standards

- **Design Language:** High-clarity enterprise analytical SaaS aesthetic (clean neutral canvas `#F8FAFC`, elevated white cards `#FFFFFF` with `1px solid #E2E8F0` hairlines, deep slate typography `#0F172A`, high-contrast indigo primary action `#4F46E5`).
- **Semantic CX Color Palette (Colorblind-Safe WCAG AA Verified):**
  - Positive / Praise / Gained Impact: `#059669` (Emerald-600) with light highlight `#D1FAE5` + upward triangle icon.
  - Neutral / Passive: `#64748B` (Slate-500) with `#F1F5F9`.
  - Negative / Issue / Lost Impact: `#DC2626` (Red-600) with light highlight `#FEE2E2` + downward triangle icon.
  - Anomaly / Warning: `#D97706` (Amber-600).
- **Typography:** `Inter` for UI/prose; `JetBrains Mono` with `tabular-nums` on all KPI scorecards, NPS/Impact numbers, timestamps, and Boolean Query DSL editor.
- **Accessibility & Keyboard Navigation:** WCAG 2.1 AA contrast (`>= 4.5:1`), full ARIA roles on slide-overs/modals/tables, keyboard shortcut palette (`Cmd/Ctrl+K` global jump to Space/Theme/Observation/Lyra; `/` focuses Feedback search; `Esc` closes active slide-over).

---

## 4. Detailed UX & Interaction Blueprints for All 9 Core Screens

### Screen 1: Proactive Insights Homepage (`/insights`)
- **Header Bar:** Prominent **Space Selector Dropdown** (showing Space name + 30d feedback volume), Period Selector (`Latest Week: Mon Dec 7 – Sun Dec 13` | `Q4 2026` | historical archive), and quick-launch **"Ask Lyra about this Space"** input pill.
- **Story Grid (4 Distinct Story Cards):**
  1. **Top Issues** (Red accent badge, `Weekly • Mon–Sun`)
  2. **Top Praises** (Emerald accent badge, `Weekly • Mon–Sun`)
  3. **Growing Issues** (Amber velocity accent badge, `Weekly WoW Rising`)
  4. **Feature Requests** (Indigo demand accent badge, `Quarterly Synthesis`)
- **Card Content:** Headline, 2-line Executive Summary teaser, top 3 ranked Observation bullets with WoW/QoQ delta pills (`+42% ↑`), mini ECharts sparkline, pin icon, and **"Read Full Story"** button.
- **Story Drill-Down View / Drawer (Mandatory 4 Sections):**
  1. *Executive Summary* block + **Ask Lyra to dig deeper** (creates seeded `lyra_conversations` with Space + Story filters), **Export PDF**, and **Share to Slack** actions.
  2. *Related Observations* list (each clickable -> opens Observation Slide-Over Inspector with trend & curation actions).
  3. *Quantified Metrics & Charts* (interactive ECharts bar/line rendered from `metrics_payload`).
  4. *Verbatim Customer Quotes* (3–8 quote cards with source badge, score chip, and click-through to parent feedback).

### Screen 2: Lyra Agent Workspace (`/lyra`)
- **3-Column Responsive Layout:**
  - **Left Rail (260px, collapsible):** Active Space filter selector, **New Analysis** CTA, search/grouped conversation history (`web`, `slack`, `teams` badges).
  - **Center Chat Stream:** Prompt starter chips (*"Why did NPS drop last month?"*, *"Top churn drivers in Enterprise accounts"*, *"Compare iOS vs Android checkout bugs"*). During SSE streaming:
    - Displays live collapsible **Reasoning & Tool Trace pills** (`Queried Impact Analysis (N=4,820)` -> `Retrieved 12 verified snippets`).
    - Streams formatted Markdown with interactive inline metric badges (`[M1]` hover tooltip showing exact formula + $N$) and clickable verbatim quote chips (`[Q1]` opens parent feedback in Slide-Over with bold highlight).
    - Renders **Action Confirmation Card** when Lyra proposes external side effects (e.g., *"Create Jira ticket PROD-? for 'Apple Pay timeout'?"* with **Confirm & Create** / **Cancel** buttons).
    - Displays 3 contextual **Follow-up Suggestion chips** below every assistant turn.
  - **Right Artifact Canvas (45% width when artifact active):** Renders generated `lyra_artifacts` (`chart_spec` live interactive ECharts, `impact_table`, `executive_brief`, `observation_comparison`) with toolbar actions: **Add to Dashboard**, **Copy Link**, **Create External Share Link** (`share_externally`), **Export PDF/CSV** (`export_data`).

### Screen 3: Feedback Explorer (`/feedback`)
- **Sticky Unified Filter Bar:** Space pill, Date Range Picker (with Free 90d lookback notice badge when clamped), Channel/Source, Data Type, Category/Theme multi-select, Observation, Sentiment toggles (`Pos|Neu|Neg`), Score slider, Language, and `+ Add Custom Attribute` dynamic popover driven by `GET /api/v1/attributes`.
- **Search & Query Bar:**
  - Mode toggle: `Keyword (Boolean DSL)` vs `Semantic / Hybrid AI` (Enterprise lock tooltip on Free).
  - Real-time syntax highlighting & inline error indicator for Boolean DSL (`("apple pay" OR "paypal") AND NOT "refund"`).
  - Right-aligned **"✨ Summarize View"** button (opens SSE Instant AI Summary Drawer grounded strictly in the active filter cohort) and **Export CSV** button.
- **Virtualized Feedback Feed (`TanStack Table` / virtual list):**
  - Each `FeedbackCard` displays: Channel/Source icon, `data_type` & color-coded score pill (`NPS 2 — Detractor`), UTC/local timestamp, language chip (`DE -> EN` with **"Show Original"** toggle), custom attribute pills, and parent text with **`observation_snippets` spans rendered in bold colored highlight** (`<mark class="font-semibold bg-red-100">...`).
  - Footer row: ABSA Theme + Sentiment pills (e.g., `Product Quality +`, `Shipping Speed −`), linked Observation chips, and conditional **"Reveal PII"** button (shown strictly when `has_pii_vault && can('view_pii')`, prompting for audit reason modal).
- **Slide-Over Observation Detail Panel:** Clicking any highlighted snippet or Observation chip opens a 520px right slide-over displaying Observation title/summary, 12-week volume sparkline, linked Themes, sibling snippets, and inline curation controls (gated by `edit_observations` / `manage_observations`).

### Screen 4: Analytics & Impact Analysis Studio (`/analytics`)
- **Top Control Strip:** View tabs (`Overview Metrics` | `Trends & Breakdown` | `Impact Analysis`), unified Filter Bar, Period-over-Period selector (`WoW`, `MoM`, `QoQ`, `YoY`, `Custom`), and **Save as Report** button.
- **Overview Metrics KPI Row:** Scorecards for NPS, CSAT, CES, Average Score, Response Volume, Net Sentiment, Positivity Index, Negativity Index — each displaying headline value, PoP delta arrow, statistical significance dot (`p < 0.05`), and sample size $N$.
- **Single Data-Type Guardrail UX (Average Score):**
  - When user selects `Average Score` while active filters span `> 1` `data_type` (or backend returns `422 SINGLE_DATA_TYPE_REQUIRED`), the chart container renders an informative inline banner: *"Average Score cannot combine mixed scales (e.g., 0–10 NPS and 1–5 App Reviews). Pick a single Data Type below:"* with one-click radio pills for each available `data_type`.
- **Impact Analysis Studio (Enterprise):**
  - Metric switcher (`NPS` | `Net Sentiment` | `Average Score`), Sort selector (`Total Magnitude`, `Biggest Drag`, `Biggest Driver`, `Biggest PoP Drop`), Minimum mentions slider (default 5).
  - **ECharts Diverging Horizontal Bar Chart:**
    - Center axis at `0`; red negative impact bars extending left (`-18.4 pts`), emerald positive impact bars extending right (`+24.2 pts`) — dual-sentiment themes visibly render BOTH bars on the same row!
    - Optional diamond PoP overlay markers showing prior-period impact for instant shift attribution.
    - Footer integrity bar displaying `200-Point Scale Accounting` (collapsible breakdown of `Neutral/Passive Baseline` + `Unthemed Residual` proving exact score reconstruction).
    - Clicking any positive or negative bar opens Feedback Explorer pre-filtered to `(theme_id, sentiment)`.

### Screen 5: Dashboards & Reports (`/dashboards`, `/reports`)
- **Report Builder (`/reports/new`):** Left panel configures Chart Type (all 9 canonical types), Metric, Breakdown Dimension, Granularity, PoP comparison, and Filter DSL; right canvas live-renders ECharts / TanStack Table preview with **Save Report** and **Add to Dashboard**.
- **Dashboard Canvas (`/dashboards/:id`):**
  - Header: Dashboard name, visibility badge (`Private` / `Space` / `Org`), **Global Dashboard Filter Bar** (propagates overrides to all unpinned widgets), **Edit Layout** toggle (`manage_reports`), **Share** modal (`share_externally` generates external token link with optional passcode & expiry + revoke table), **Export PDF/CSV** dropdown (`export_data`).
  - 12-column `react-grid-layout` grid; each widget card shows title, pinned-filter indicator, hover drill-down link, and resize/drag handles in Edit mode.

### Screen 6: Taxonomy & Observations Manager (`/taxonomy`, `/observations`)
- **Taxonomy Tab (`/taxonomy`):**
  - Two-pane layout: Left collapsible `Category -> Theme` tree (showing Free Universal read-only badge vs Enterprise Bespoke version tag + 30d mention counts); Right inspector for selected Theme: `name`, `description`, `is_feature_request_theme` toggle, **Query Rules Editor** (`boolean_expression` with live test matcher, `positive_examples`, `negative_examples`, similarity slider), **Save & Backfill** modal (choose date range -> displays Realtime backfill progress bar), and **Archive Theme**.
- **Observations Tab (`/observations`):**
  - Filterable table (`Issues` | `Praises` | `All`) with multi-select checkboxes for **Merge Observations** (`manage_observations`).
  - **Curation Controls & Guardrails:**
    - *Rename / Edit Summary (`edit_observations`):* Inline save with `Manually Curated` badge.
    - *Manage Linked Themes (`edit_observations`):* Add Theme combobox; on existing theme chips, the `×` remove button is **disabled with tooltip** *"Observations must keep at least 1 linked theme"* whenever `linked_themes.length === 1` (backed by DB trigger + API `422`).
    - *Remove Snippet (`manage_observations`):* Confirmation popover explaining *"This snippet will be permanently detached and will NOT be auto-reassigned to another Observation."*
    - *Irreversible Merge Observations Modal (`manage_observations`):* Lists selected Source Observations -> Target Observation picker -> red warning callout *"Permanent & Irreversible: All snippets and linked themes will move to target and sources will be archived."* -> mandatory text input requiring exact string `"MERGE"` before enabling confirm button.

### Screen 7: Workflows, Alerts & Anomaly Center (`/anomalies`, `/workflows`)
- **Anomaly Center (`/anomalies`):** Severity summary cards (`Critical`, `High`, `Medium`, `Low`), filterable timeline feed showing detected value vs expected seasonal baseline + Z-score + sample size $N$, expandable ECharts baseline-vs-spike band chart, top contributing Observations, and 1-click actions: **Acknowledge**, **Dismiss**, **Investigate in Lyra**, **Create Jira/Linear Ticket**.
- **Workflows Studio (`/workflows`):** Table of automated rules with Active switch, Last Run status, and **Test Run** button. Visual 3-step **Workflow Rule Builder**:
  1. *Trigger:* Scheduled Digest (cron builder in org timezone) OR Anomaly Detected (Space/Theme/Severity) OR Metric/Volume Threshold (+ cooldown minutes).
  2. *Action Target:* Email, Slack channel, Microsoft Teams, Jira Project, Linear Team, or Outbound Webhook (with HMAC signing secret generator).
  3. *Run History Drawer:* Inspects `workflow_runs` HTTP codes, created ticket links, and cooldown skips.

### Screen 8: Data Sources & Integrations Hub (`/integrations`)
- **Active Sources Grid:** Cards showing health pill (`Healthy`, `Degraded`, `Auth Expired`, `Paused`), last sync time, items synced, **Sync Now** button, and **Sync History** drawer (with downloadable row-error CSV when partial/rejected rows occurred).
- **70-Connector Catalog (`/integrations/catalog`):** Instant search + 6 category filter tabs (`Surveys`, `Support & Chat`, `Reviews`, `Social & Community`, `Voice & Calls`, `CRM & Analytics`); Free tier shows active source counter (`1 / 1 sources used`) and locks Enterprise-only categories.
- **3-Step CSV / JSON Uploader Wizard (`/integrations/csv-upload`):**
  1. *Upload:* Drag-and-drop zone uploading directly via Supabase Storage presigned URL with progress bar (enforces 10 MB Free / 250 MB Enterprise limit).
  2. *Column Mapper:* Side-by-side preview mapping CSV headers to `text`, `created_at`, `score`, `external_id`, `data_type`, and typed custom attributes (shows Free tier `5/5 custom attributes` meter).
  3. *Validation Preview & Quota Check:* Displays valid/warning/invalid row counts, remaining monthly quota impact bar (blocks commit with Upgrade CTA if Free org would exceed 1,000 items), downloadable rejected-rows CSV, and **Start Import** button.
- **Direct Audio Upload Modal (Enterprise):** Drag-and-drop `.mp3/.wav/.m4a/.ogg` -> presigned Storage upload -> tracks transcription + diarization progress live via Realtime.

### Screen 9: Admin, Security & Billing Console (`/admin/*`)
- **Billing & Quota Usage (`/admin/billing`):** Current plan card (`Free $0 Forever` vs `Enterprise`), live horizontal progress gauge of `items_ingested / monthly_limit` with 80% warning marker and 100% hard-halt state, 6-month usage bar chart, active seats (`X / 20` on Free; `X / Unlimited` on Enterprise), active sources meter, and **Request Enterprise Upgrade** modal.
- **Members & Data Permissions (`/admin/members`):** Invite drawer with Role picker + **Restrict to Assigned Spaces** toggle + **Allowed Data Sources** multi-select.
- **Custom Roles & RBAC Matrix (`/admin/roles`):** Interactive 21-permission checkbox grid grouped by category (`Data Access`, `Privacy`, `Curation`, `Taxonomy`, `Workspaces`, `Reporting`, `Automation`, `Ingestion`, `Developer`, `Identity`, `Compliance`, `MCP Scope`), clearly marking built-in system roles read-only.
- **Spaces Manager (`/admin/spaces`):** Create/edit Spaces using the shared `UnifiedFilterBar` with live 30-day matched volume preview and member assignment.
- **Security & Privacy (`/admin/security`):** SAML 2.0 / OIDC / Okta metadata configurator, Verified Domains list, **Enforce Organization-Wide MFA** toggle, PII Redaction Policy (`Irreversible Mask` vs Enterprise `Encrypted Reversible Vault`), and `pii_allowlist` tag input.
- **API Keys & MCP Tokens (`/admin/api-keys`):** Create scoped `ingestion` or `mcp` (`mcp_read` / `mcp_act` + Space scope) keys displaying secret **strictly once** in copy modal + one-click revoke.
- **GDPR Erasure Console (`/admin/gdpr`):** Submit subject deletion by `author_external_id`, `email` (hashed client/server-side), or `feedback_ids`; monitor live cascade progress (`PG rows deleted` + `ChromaDB vectors purged` + `Storage cleaned`) and download signed JSON/PDF Compliance Certificate.
- **Audit Logs & AI Governance (`/admin/audit`, `/admin/governance`):** Filterable immutable `audit_logs` & `mcp_audit_logs` viewer + ISO 42001 / EU AI Act Governance dashboard displaying active `taxonomy_version`, pinned embedding/ABSA/LLM models, prompt template hashes, 30-day human override drift chart, and `Zero Cross-Tenant Training: Enforced` attestation.
