# Unified Customer Intelligence Platform (Chattermill Clone) — Complete Feature Specification (`features.md`)

> **Document Scope:** Exhaustive, feature-for-feature functional specification of an enterprise AI-powered Unified Customer Intelligence & Voice of the Customer (VoC) platform cloned from Chattermill. Every feature carries a canonical Feature ID (`F-XX.Y`), explicit **Free Tier** vs. **Paid / Enterprise Tier** entitlements, hard/soft quota rules, edge cases, RBAC permission requirements, and UI actions.
>
> **Cross-References:** [Architecture.md](./Architecture.md) | [Database_Schema.md](./Database_Schema.md) | [API_Contract.md](./API_Contract.md) | [AI_ML_Pipeline.md](./AI_ML_Pipeline.md) | [UI_UX_Specs.md](./UI_UX_Specs.md) | [Verification_Audit_QA.md](./Verification_Audit_QA.md) | [plan.md](./plan.md) | [progress.md](./progress.md)

---

## 1. Canonical Feature Index & Tier Comparison Matrix

| Feature ID | Domain | Feature Name | Free Tier ($0 Forever) | Paid / Enterprise Tier |
| :--- | :--- | :--- | :--- | :--- |
| `F-01.1` | Plans & Quotas | Core Plan Entitlements | 1 channel/source, 1,000 items/mo hard cap, up to 20 users, 90-day Observation lookback | Unlimited users (no per-seat fee), custom monthly volume quota, full historical lookback |
| `F-01.2` | Plans & Quotas | Enterprise Platform Entitlements | Not included | 65+ connectors, Ingestion API, Webhooks, MCP Server, bespoke taxonomy, Lyra Agent, Proactive Insights, Spaces, Impact Analysis, Anomalies, Workflows, SSO/MFA/RBAC/PII/Audit/GDPR |
| `F-01.3` | Plans & Quotas | Monthly Volume Quota Enforcement | Hard halt at 1,000 items/mo + quarantine + upgrade CTA | Soft burst grace (10% overage buffer) + CSM/admin alerts + configurable hard cap |
| `F-01.4` | Plans & Quotas | Feature & Seat Gate Enforcement | Backend middleware (`402`/`403`) + UI lock badges & upgrade modals | Entitlement flags configurable per Enterprise contract |
| `F-02.1` | Ingestion | Survey Connectors (5 native) | 1 basic survey connector (if chosen as single allowed source) | All 5 survey connectors unlimited instances |
| `F-02.2` | Ingestion | Support Ticket & Live Chat Connectors (15 native) | 1 basic support connector (if chosen as single allowed source) | All 15 support/chat connectors unlimited instances |
| `F-02.3` | Ingestion | Product & App Review Connectors (18 native) | 1 basic public review connector (if chosen as single allowed source) | All 18 review connectors unlimited instances |
| `F-02.4` | Ingestion | Social Media & Community Connectors (10 native) | Locked (Upgrade required) | All 10 social/community connectors |
| `F-02.5` | Ingestion | Call Transcript & Voice Connectors (10 native + Audio Upload) | Locked (Upgrade required) | All 10 voice connectors + direct audio upload transcription |
| `F-02.6` | Ingestion | CRM, Product Analytics & Engagement Connectors (12 native) | Locked (Upgrade required) | All 12 CRM/analytics/engagement connectors (70 total named connectors) |
| `F-02.7` | Ingestion | Bulk CSV & JSON Uploader | Included (counts toward 1,000/mo quota; max 10 MB/file) | Included (max 250 MB/file, async chunked ingestion) |
| `F-02.8` | Ingestion | REST Ingestion API | Locked (Upgrade required) | Included (single & batch endpoints, unlimited custom JSONB attributes) |
| `F-02.9` | Ingestion | Inbound Webhooks | Locked (Upgrade required) | Included (HMAC-SHA256 verified, replay protected, unlimited endpoints) |
| `F-03.1` | Preprocessing | Exact & Fuzzy Deduplication | Included | Included + configurable dedup window & cross-source merge rules |
| `F-03.2` | Preprocessing | Text Normalization & Boilerplate Stripping | Included | Included |
| `F-03.3` | Preprocessing | 100+ Language Detection & Auto-Translation | Included (dual storage: original + English) | Included (dual storage + glossary hints) |
| `F-03.4` | Preprocessing | Automated PII Detection & Redaction | Standard irreversible redaction for emails/phones/SSNs/cards | Configurable entity policies + Enterprise encrypted reversible PII vault (`view_pii`) |
| `F-04.1` | Lyra AI Core | Hierarchical Taxonomy (`Category -> Theme`) | Universal pre-built taxonomy (read-only) | Bespoke/custom-trained taxonomy + version pinning |
| `F-04.2` | Lyra AI Core | Multi-Label Theme Classification & Custom Themes | Universal auto-classification only | Auto-classification + Admin custom theme CRUD, query rules & historical backfill |
| `F-04.3` | Lyra AI Core | Aspect-Based Sentiment Analysis (ABSA) | Included | Included (custom domain calibration) |
| `F-04.4` | Lyra AI Core | Observations Auto-Clustering (Issues & Praises) | Included (90-day lookback window) | Included (full historical depth + custom clustering thresholds) |
| `F-04.5` | Lyra AI Core | Verbatim Snippet Extraction & Bold Highlighting | Included | Included |
| `F-04.6` | Lyra AI Core | Observation Curation & Irreversible Merge | View-only on Free tier | Full rename, theme link/unlink (>=1 invariant), snippet remove, irreversible Merge + audit |
| `F-05.1` | CX Analytics | Core CX Metrics (NPS, CSAT, CES, Avg Score, Volume) | Included | Included |
| `F-05.2` | CX Analytics | Proprietary Sentiment Metrics (Net Sentiment, Distribution, Pos/Neg Index) | Included | Included |
| `F-05.3` | CX Analytics | Period-over-Period Comparison (WoW, MoM, QoQ, YoY, Custom) | WoW & MoM within 90-day window | Full WoW, MoM, QoQ, YoY & arbitrary custom ranges + significance testing |
| `F-05.4` | CX Analytics | Impact Analysis (200-Point Decomposition) | Locked (Preview blurred + Upgrade CTA) | Full NPS, Net Sentiment & Average Score Impact Analysis + PoP shift |
| `F-05.5` | CX Analytics | Real-Time Statistical Anomaly Detection | Locked (Upgrade required) | Full multi-signal anomaly detection, severity scoring & alert routing |
| `F-06.1` | Agentic CX | Spaces (Team/Product/Region Scoped Workspaces) | Single default "All Feedback" Space only | Unlimited Spaces with filter rules, RBAC scoping & independent Stories |
| `F-06.2` | Agentic CX | Proactive Insights & Stories (4 Autonomous Story Types) | Locked (Static sample preview + Upgrade CTA) | Autonomous scheduled weekly/quarterly Stories per Space |
| `F-06.3` | Agentic CX | Lyra Agent (Conversational CX Copilot & Artifacts) | Locked (or 5 trial messages/month optional sandbox flag, default locked) | Full grounded chat, follow-ups, task delegation, shareable artifacts, Slack/Teams bot |
| `F-06.4` | Agentic CX | MCP (Model Context Protocol) Server | Locked (Upgrade required) | Full Streamable HTTP / SSE MCP server with OAuth2/API-key `mcp_read`/`mcp_act` scopes |
| `F-07.1` | Exploration | Unified Filter Bar & Boolean Query DSL | Standard facets (date, theme, sentiment, score; max 5 custom attributes) | Full facets + unlimited custom JSONB attributes + nested boolean Query DSL |
| `F-07.2` | Exploration | Hybrid Semantic & Full-Text Search | Keyword full-text search only | Hybrid ChromaDB semantic + PostgreSQL full-text RRF search |
| `F-07.3` | Exploration | Feedback Feed & Slide-Over Inspector | Included | Included + original/translated toggle + PII reveal (if permitted) |
| `F-07.4` | Exploration | Instant Click-to-Generate AI Summaries | Locked (Upgrade required) | Included on any filtered view with verified quote citations |
| `F-08.1` | Reporting & BI | Custom Report Builder | Up to 3 saved reports; basic charts (line, bar, KPI, table) | Unlimited reports; all chart types including Diverging Impact Analysis |
| `F-08.2` | Reporting & BI | Multi-Widget Drag-and-Drop Dashboards | 1 standard dashboard (max 6 widgets) | Unlimited custom dashboards & widgets + global filter overrides |
| `F-08.3` | Reporting & BI | Internal & External Read-Only Sharing | Internal team sharing only | Internal sharing + token-scoped external share links (expiry/passcode) |
| `F-08.4` | Reporting & BI | CSV & PDF Exports | CSV export up to 1,000 rows | Unlimited async CSV + branded executive PDF exports via Supabase Storage |
| `F-09.1` | Workflows | Scheduled Report & Story Digests | Locked (Upgrade required) | Cron-scheduled digests to Email, Slack, Microsoft Teams |
| `F-09.2` | Workflows | Anomaly & Threshold Alerting Rules | Locked (Upgrade required) | Real-time anomaly/threshold triggers with cooldown deduplication |
| `F-09.3` | Workflows | Issue Tracker (Jira/Linear) & Outbound Webhooks | Locked (Upgrade required) | Native Jira/Linear ticket creation + HMAC-signed outbound webhooks |
| `F-10.1` | Security & Gov | Multi-Tenant Orgs, SSO (SAML/OIDC/Okta) & 2FA/MFA | Email/password + optional user-enabled TOTP 2FA | Enforced org-wide MFA + SAML 2.0 / OIDC / Okta SSO + domain verification |
| `F-10.2` | Security & Gov | Granular RBAC & Data-Level Permissions | Fixed 2 roles (`admin`, `viewer`) up to 20 seats | Unlimited seats, 4 built-in + unlimited Custom Roles, 21 granular permissions, Space/Source ACLs |
| `F-10.3` | Security & Gov | GDPR / CCPA Cascade Right-to-Erasure | Self-service account deletion | Full subject erasure cascading across PostgreSQL, ChromaDB, Storage & rollups + compliance cert |
| `F-10.4` | Security & Gov | Immutable Audit Logs | 7-day auth event log | Full immutable audit trail across all security, curation, export, PII & MCP actions |
| `F-10.5` | Security & Gov | Insight & AI Governance (ISO 42001 / EU AI Act) | Standard tenant isolation | Model/taxonomy version pinning, drift telemetry, prompt audit, strict zero-cross-tenant training |

---

## 2. Canonical RBAC Permission Registry

Every backend endpoint, MCP tool, and frontend control enforces these exact 21 permission slugs stored in `permissions` and assigned via `role_permissions`:

| Permission Slug | Category | Exact Capability Granted | Default Built-In Role Matrix (`owner` / `admin` / `editor` / `viewer`) |
| :--- | :--- | :--- | :--- |
| `view_feedback` | Data Access | Read feedback feed, search feedback, inspect metadata (within allowed Spaces/Sources) | `owner`, `admin`, `editor`, `viewer` |
| `view_analytics` | Data Access | View metrics, dashboards, reports, impact analysis, anomalies, proactive stories | `owner`, `admin`, `editor`, `viewer` |
| `view_pii` | Privacy | Reveal unredacted PII from encrypted vault for authorized compliance reviews (audited) | `owner`, `admin` (opt-in) |
| `edit_observations` | Curation | Rename Observations; add or remove linked Themes (enforcing `>= 1` linked theme invariant) | `owner`, `admin`, `editor` |
| `manage_observations` | Curation | Remove individual Snippets from an Observation; execute irreversible Merge Observations | `owner`, `admin` |
| `manage_themes` | Taxonomy | Create, edit, rename, archive custom Themes; edit query rules; trigger historical backfill | `owner`, `admin` |
| `manage_spaces` | Workspaces | Create, edit, archive Spaces; define Space filter rules; assign Space members | `owner`, `admin` |
| `manage_reports` | Reporting | Create, edit, delete custom Reports and Dashboards | `owner`, `admin`, `editor` |
| `share_externally` | Reporting | Generate, rotate, or revoke token-scoped external read-only share links | `owner`, `admin` |
| `export_data` | Data Export | Initiate CSV and PDF exports (audited in `audit_logs`) | `owner`, `admin`, `editor` |
| `use_lyra_agent` | Agentic CX | Start Lyra Agent conversations, ask follow-ups, generate/share artifacts | `owner`, `admin`, `editor`, `viewer` |
| `manage_workflows` | Automation | Create, edit, enable/disable, delete scheduled digests, anomaly alerts, Jira/Linear/Webhook actions | `owner`, `admin`, `editor` |
| `manage_integrations` | Ingestion | Connect/disconnect channels, configure OAuth/webhooks, run CSV imports, trigger manual syncs | `owner`, `admin` |
| `manage_api_keys` | Developer | Issue, scope, rotate, and revoke Ingestion API keys and MCP Server tokens | `owner`, `admin` |
| `manage_users` | Identity | Invite/deactivate organization members, assign roles, configure SSO (SAML/OIDC) & MFA policies | `owner`, `admin` |
| `manage_roles` | Identity | Create, edit, and delete Custom Roles and modify `role_permissions` mappings | `owner`, `admin` |
| `manage_billing` | Billing | View subscription tier, update billing contact, inspect quota consumption, initiate upgrades | `owner` |
| `manage_gdpr` | Compliance | Submit and verify GDPR/CCPA subject erasure requests and download erasure certificates | `owner`, `admin` |
| `view_audit_logs` | Compliance | Query and export `audit_logs` and `mcp_audit_logs` | `owner`, `admin` |
| `mcp_read` | MCP Scope | External MCP client scope: list spaces, query metrics, run impact analysis, search observations, fetch cited quotes | Scoped per API key / OAuth token |
| `mcp_act` | MCP Scope | External MCP client scope: create Jira/Linear tickets, trigger digest workflows, save report artifacts | Scoped per API key / OAuth token |

---

## 3. Detailed Feature Specifications by Domain

### Domain F-01: Plans, Subscriptions & Quota Enforcement

#### `F-01.1` Free Tier Entitlements ($0 Forever)
- **Quota Limits:**
  - `max_active_sources = 1` (either CSV Uploader OR 1 active basic connector from Surveys/Support/Reviews).
  - `monthly_feedback_limit = 1000` feedback items per calendar month (UTC `YYYY-MM-01 00:00:00Z` to month end).
  - `max_users = 20` active or pending-invite members per organization.
  - `observation_lookback_days = 90` rolling days for Observation clustering and historical views.
  - `max_custom_attributes = 5` registered custom metadata keys per organization.
  - `max_saved_reports = 3`, `max_dashboards = 1`, `max_widgets_per_dashboard = 6`.
- **AI Model Entitlement:** Universal pre-built multi-industry taxonomy (`is_universal = true`), read-only; no custom theme creation.
- **Support:** Self-service documentation links embedded in UI help drawer.

#### `F-01.2` Paid / Enterprise Tier Entitlements
- **No Per-Seat Pricing Model:** `max_users = NULL` (unlimited organization members; pricing scales strictly by committed monthly feedback volume and Enterprise modules).
- **Custom Quotas:** `monthly_feedback_limit` set per contract (e.g., 50,000; 250,000; 1,000,000; 10,000,000+ items/month), `observation_lookback_days = NULL` (unlimited historical depth), `max_active_sources = NULL`, `max_custom_attributes = NULL`.
- **Full Feature Unlock:** All 70 cataloged connectors, REST Ingestion API, Inbound Webhooks, MCP Server, Bespoke/Custom-Trained Taxonomy & Custom Themes, Full Lyra Agent + Proactive Insights + Spaces, Impact Analysis + Anomaly Detection + Automated Workflows, SSO (SAML/OIDC/Okta), Enforced MFA, Custom RBAC Roles, Space/Source Data Permissions, Reversible PII Vault, Immutable Audit Logs, GDPR Cascade Erasure, and ISO 42001 / EU AI Act AI Governance dashboard.

#### `F-01.3` Monthly Volume Quota Enforcement Lifecycle
- **Tracking Mechanism:** Atomic PostgreSQL counter in `usage_quotas(organization_id, period_month)` incremented inside the ingestion transaction using `UPDATE usage_quotas SET items_ingested = items_ingested + $delta WHERE ... RETURNING items_ingested, monthly_limit`.
- **Thresholds & State Transitions:**
  1. **< 80% Usage (`status = 'active'`):** Normal ingestion and AI enrichment.
  2. **80%–99% Usage (`status = 'warning'`):** Emits a one-time-per-month email + in-app banner warning to `owner`/`admin` users; ingestion continues uninterrupted.
  3. **100% Usage on Free Tier (`status = 'halted'`):**
     - **Hard Stop:** Incoming feedback items exceeding `1,000` are **rejected** at the CSV/Connector/API boundary with HTTP `402 Payment Required` (`error_code = 'MONTHLY_QUOTA_EXCEEDED'`), and any already-queued unprocessed items transition to `processing_status = 'quota_halted'` without invoking NLP/LLM workers.
     - Existing processed data (<= 1,000 items) remains 100% readable in dashboards and Feedback Explorer.
     - Persistent non-dismissible top banner displays: *"Monthly limit of 1,000 feedback items reached. Processing is paused until the 1st of next month or until you upgrade."* with an **Upgrade to Enterprise** CTA.
     - **Reset:** `pg_cron` job at `00:00 UTC` on day 1 of each month creates the new `usage_quotas` row and optionally offers one-click resume for quarantined items if within the new quota.
  4. **100%–110% Usage on Enterprise Tier (`status = 'grace_overage'`):** Soft burst grace buffer allows continuous ingestion without customer downtime while emitting an overage alert to organization owners and billing telemetry; >110% enforces configurable hard cap if `hard_cap_enabled = true`.
- **Edge Cases:**
  - Duplicate items filtered out by `F-03.1` BEFORE NLP enrichment do **not** increment `items_ingested`.
  - GDPR-deleted items do **not** decrement historical monthly consumption counters (prevents quota gaming via delete-and-reupload loops).
  - Historical backfill re-tagging (`F-04.2`) does **not** count against monthly ingestion quota.

#### `F-01.4` Feature, Channel & Seat Gate Enforcement
- Every tier-gated API route checks `org.entitlements` loaded from `plan_subscriptions` via FastAPI dependency injection (`require_entitlement("impact_analysis")`), returning `403 Forbidden` with `error_code = 'PLAN_UPGRADE_REQUIRED'` and `required_tier = 'enterprise'`.
- Adding a 21st member on Free tier returns `403 Forbidden` (`SEAT_LIMIT_REACHED`).
- Adding a 2nd active data source on Free tier returns `403 Forbidden` (`SOURCE_LIMIT_REACHED`) until the existing source is disconnected or org upgrades.
- Querying Observations older than 90 days on Free tier automatically clamps `date_from` to `NOW() - INTERVAL '90 days'` and attaches response header `X-Lookback-Clamped: 90d`.

---

### Domain F-02: Feedback Channels & Unified Ingestion

Every connector outputs a normalized `CanonicalFeedbackPayload` into the unified ingestion pipeline (`data_type`, `external_id`, `source_created_at`, `raw_text`, `score`, `score_scale_min`, `score_scale_max`, `author_external_id`, `attributes` JSONB).

#### Complete 70-Connector Catalog (`F-02.1` through `F-02.6`)

| Sub-Feature | Category | Data Types Supported | Named Native Connectors (70 Total) | Sync Modes |
| :--- | :--- | :--- | :--- | :--- |
| `F-02.1` | Surveys (5) | `nps`, `csat`, `ces`, `custom_survey` | 1. Qualtrics, 2. Typeform, 3. SurveyMonkey, 4. Delighted, 5. Refiner | OAuth2/API Key Polling + Inbound Webhook |
| `F-02.2` | Support Tickets & Live Chat (15) | `support_ticket`, `live_chat`, `csat` | 6. Zendesk, 7. Intercom, 8. Freshdesk, 9. Salesforce Service Cloud, 10. Gorgias, 11. Help Scout, 12. Front, 13. HubSpot Service Hub, 14. Jira Service Management, 15. LiveChat, 16. Drift, 17. Kustomer, 18. Gladly, 19. Kayako, 20. Zoho Desk | OAuth2 Incremental Cursor Polling + Webhook (multi-turn thread concatenation with customer/agent role tags) |
| `F-02.3` | Product & App Reviews (18) | `app_review`, `product_review`, `public_review` | 21. Trustpilot, 22. G2, 23. Apple App Store, 24. Google Play Store, 25. Shopify, 26. Bazaarvoice, 27. Yotpo, 28. Feefo, 29. Reviews.io, 30. Capterra, 31. Amazon Reviews, 32. Google Business Profile, 33. TripAdvisor, 34. Glassdoor, 35. Reevoo, 36. PowerReviews, 37. Okendo, 38. Stamped.io | API Key / App Store Connect JWT / Service Account Polling (title + body merge, star rating 1–5) |
| `F-02.4` | Social Media & Community (10) | `social_post`, `community_post` | 39. X (Twitter), 40. Reddit, 41. Facebook, 42. Instagram, 43. LinkedIn, 44. YouTube Comments, 45. Discord, 46. Slack Community, 47. Discourse, 48. Khoros | OAuth2 Mention/Keyword/Subreddit Polling + Webhook |
| `F-02.5` | Call Transcripts & Voice (10) | `call_transcript` | 49. Gong, 50. Chorus, 51. Aircall, 52. Amazon Connect, 53. Five9, 54. Genesys Cloud, 55. Talkdesk, 56. RingCentral, 57. Twilio Flex, 58. Dialpad (+ Direct Audio Upload `.mp3`/`.wav`/`.m4a`/`.ogg` up to 100 MB) | Transcript API Fetch OR Audio Fetch -> Supabase Storage -> Python `faster-whisper` Transcription & Speaker Diarization (`Customer` vs `Agent` channel separation; ABSA targets Customer turns) |
| `F-02.6` | CRM, Product Analytics & Engagement (12) | `crm_note`, `in_app_feedback`, `enrichment_attributes` | 59. Salesforce CRM, 60. HubSpot CRM, 61. Segment, 62. Amplitude, 63. Mixpanel, 64. Braze, 65. Iterable, 66. Klaviyo, 67. Stripe Metadata, 68. Gainsight, 69. ChurnZero, 70. Pendo | OAuth2 / Webhook Event Stream + Customer Profile Attribute Join (`plan_tier`, `arr`, `country`, `tenure_months`, `order_value`) |

#### `F-02.7` Bulk CSV & JSON Uploader
- **UI Actions:** Drag-and-drop or file picker -> Direct resumable upload to Supabase Storage private bucket `raw-imports/{org_id}/{import_id}` -> Automatic schema sniffer inspects first 100 rows (delimiter auto-detection `,`, `;`, `\t`, UTF-8/UTF-8-BOM/Latin-1 decoding).
- **Column Mapper:** Interactive mapping UI requiring: `text` (required, or multi-column concatenation e.g. `title + body`), `created_at` (ISO-8601 / Unix / configurable date format), `external_id` (optional; deterministic row hash generated if omitted), `score` (optional numeric + scale config), `data_type` (`nps`, `csat`, `ces`, `app_review`, `support_ticket`, `custom`), and arbitrary remaining columns mapped to typed custom attributes (`string`, `number`, `boolean`, `date`, `enum`).
- **Validation Preview:** Displays total rows, valid rows, warning rows (empty text, unparseable date), estimated quota impact vs. remaining monthly quota, and downloadable error CSV for rejected rows.
- **Edge Cases:** Rows with empty `text` AND a valid numeric `score` (e.g., passive NPS score with blank comment) ARE ingested into `feedback_items` (contributing to NPS/CSAT/Average Score metrics and Response Volume) with `has_text = false` and skip NLP theme extraction. Rows missing BOTH text and score are rejected with row error `EMPTY_FEEDBACK_RECORD`.

#### `F-02.8` REST Ingestion API
- **Authentication:** Scoped API Key (`Authorization: Bearer cm_live_...` or `X-Project-Key`) verified via SHA-256 hash lookup in `api_keys`.
- **Single & Batch Endpoints:** `POST /api/v1/ingest/feedback` (1 item) and `POST /api/v1/ingest/feedback/batch` (up to 500 items per request).
- **Required Fields:** `data_source_id` (or `source_slug`), `data_type`, `created_at`, and at least one of `text` or `score`.
- **Optional Fields:** `external_id` (idempotency key), `author_id`, `language_hint`, `attributes` (flat JSON object up to 100 keys per item, validated against `attribute_definitions` and auto-registered on Enterprise).
- **Edge Cases:** Duplicate `external_id` within same `(organization_id, data_source_id)` updates `attributes` if `upsert=true` without re-billing quota, or returns `200 OK` with `status: "duplicate_ignored"`.

#### `F-02.9` Inbound Webhooks
- Each webhook-enabled integration receives a unique URL `/api/v1/webhooks/inbound/{integration_id}` and a signing secret stored encrypted in Supabase Vault.
- Validates provider signature header (e.g., `X-Hub-Signature-256`, `X-Zendesk-Webhook-Signature`, `Typeform-Signature`) and timestamp tolerance (<= 5 minutes) to block replay attacks.
- Persists raw payload into `webhook_events` and immediately returns `202 Accepted` (< 100ms), enqueuing an async parsing job in `job_queue`.

---

### Domain F-03: Data Preprocessing, Translation & Privacy Governance

#### `F-03.1` Exact & Fuzzy Deduplication
- **Exact Dedup:** Computes `content_hash = SHA-256(org_id | data_source_id | external_id OR normalized_text | floor_day(source_created_at))`. Unique partial index on `(organization_id, data_source_id, content_hash)` rejects identical replays deterministically.
- **Fuzzy Near-Dedup:** Flags bot spam or multi-channel double-submissions (> 0.97 cosine similarity within 24 hours for the same `author_external_id`) with `is_duplicate = true`, `duplicate_of_id = <parent_id>`; excluded from volume & NLP counts by default unless filter `include_duplicates=true` is enabled.

#### `F-03.2` Text Normalization
- Preserves raw immutable text (post-PII redaction) in `original_text`.
- Produces clean NLP input: Unicode NFKC normalization, HTML tag & entity stripping, email quote chain stripping (`On Tue, ... wrote:`, `-- \nSent from my iPhone`), URL replacement with `[URL]`, whitespace collapsing, and controlled slang/typo handling without distorting sentiment markers (e.g., preserves capitalization/punctuation cues like `"!!!"` for ABSA intensity while normalizing repeated characters `"sooooo slow"` -> `"so slow"`).

#### `F-03.3` 100+ Language Auto-Detection & Automatic Translation
- Detects language across 100+ ISO 639-1/639-3 languages (`detected_language`, `language_confidence`).
- Non-English text (`detected_language != 'en'`) is automatically translated to English via the Python LLM/translation adapter and stored in `feedback_translations` (`original_text`, `translated_text`, `source_language`, `target_language = 'en'`, `translator_model`).
- **Dual-Storage Invariant:** Both `original_text` and `translated_text` are preserved permanently (until GDPR erasure). UI defaults to `translated_text` with a one-click **"Show Original ([lang])"** toggle on every feedback card and quote chip.

#### `F-03.4` Automated PII Detection & Redaction
- **Execution Order (Strict Privacy Gate):** PII detection runs **BEFORE** persisting to `feedback_items`, **BEFORE** calling any external translation/LLM provider, and **BEFORE** generating ChromaDB embeddings.
- **Detected Entity Types:** `PERSON`, `EMAIL_ADDRESS`, `PHONE_NUMBER`, `US_SSN`, `CREDIT_CARD`, `STREET_ADDRESS`, `IP_ADDRESS`, `IBAN_CODE`, `DATE_OF_BIRTH`, `MEDICAL_LICENSE`, `PASSPORT_NUMBER`.
- **Modes:**
  - *Irreversible Masking (Default & Mandatory on Free Tier):* Replaces span with typed token (`[REDACTED_EMAIL]`, `[REDACTED_PERSON]`, `[REDACTED_PHONE]`, `[REDACTED_CARD]`, `[REDACTED_SSN]`, `[REDACTED_ADDRESS]`). Original PII is discarded from memory immediately.
  - *Enterprise Encrypted Reversible Vault (Optional Opt-In):* Stores AES-256-GCM encrypted entity spans in `feedback_pii_redactions` keyed via Supabase Vault; only users with `view_pii` permission can invoke `POST /api/v1/feedback/{id}/reveal-pii`, which logs an immutable entry in `audit_logs`.
- **Edge Case:** Brand names, product names, and public executive names configured in an organization's `pii_allowlist` are protected from false-positive `PERSON` redaction (e.g., `"Alex at support"` is redacted; `"Apple Pay"` or `"Nike Air"` is NOT redacted).

---

### Domain F-04: Lyra AI Core Intelligence

#### `F-04.1` Hierarchical Taxonomy (`Category -> Theme`)
- Two-level strict hierarchy: `categories` (e.g., *Product*, *Delivery & Fulfillment*, *Customer Support*, *Pricing & Billing*, *Mobile App*, *Checkout & Payments*) -> `themes` (e.g., *Shipping Speed*, *Damaged Packaging*, *Refund Delays*, *App Crashes*, *Agent Knowledge*).
- Every organization has an active `taxonomy_version_id` in `taxonomy_versions`.
- Free Tier uses the read-only global **Universal Taxonomy** (~12 Categories, ~85 Themes covering SaaS, E-commerce, FinTech, Travel, Consumer Apps).
- Enterprise Tier clones or builds a **Bespoke Taxonomy** tailored to domain vocabulary (e.g., *KYC Verification*, *Card Activation*, *Seat Upgrade*), supporting versioned transitions without corrupting historical trend lines.

#### `F-04.2` Multi-Label Theme Classification & Custom Theme Management
- A single feedback item can match `0..N` Themes (typically 1–6 themes per multi-sentence comment).
- **Admin Custom Theme CRUD (`manage_themes`):**
  - Create Theme: `category_id`, `name`, `description` (natural-language semantic definition used by classifier), optional `query_rules` (boolean keyword/phrase + semantic similarity threshold rules stored in `theme_rules`).
  - Edit Definition / Rename: Immediately updates taxonomy metadata; prompts admin: *"Apply updated rules only to new feedback, or trigger historical backfill?"*
  - Archive Theme: Soft-deletes (`archived_at = NOW()`), stops future tagging while preserving historical reporting integrity.
  - **Historical Backfill Re-Tagging:** Enqueues chunked `backfill_theme` jobs in `job_queue` across the chosen date range (e.g., last 12 months), re-evaluating theme mentions & refreshing `daily_theme_rollups` with real-time progress bar via Supabase Realtime.

#### `F-04.3` Aspect-Based Sentiment Analysis (ABSA)
- Evaluates sentiment strictly at the **clause/aspect level** for each assigned Theme rather than a single document-level score.
- Example: *"The fabric quality is phenomenal, soft and durable, but delivery took 14 days and tracking never updated."*
  - Theme `Product Quality` -> `sentiment = 'positive'`, `confidence = 0.96`
  - Theme `Delivery Speed` -> `sentiment = 'negative'`, `confidence = 0.98`
  - Theme `Order Tracking` -> `sentiment = 'negative'`, `confidence = 0.94`
- Output stored in `feedback_theme_mentions` (`sentiment IN ('positive', 'neutral', 'negative')`, `sentiment_score FLOAT [-1.0, +1.0]`, `confidence FLOAT [0.0, 1.0]`).

#### `F-04.4` Observations Auto-Clustering (Precision Insights)
- Beneath Themes, Lyra AI automatically clusters semantically equivalent customer issues and praises into granular **Observations** (e.g., under Theme `Checkout & Payments` -> Observation `"Apple Pay fails with timeout error on iOS 18 Safari"` [`type = 'issue'`], and Observation `"One-click Apple Pay checkout feels instant"` [`type = 'praise'`]).
- Each Observation stores: `title`, `summary`, `observation_type` (`issue` | `praise`), `status` (`active` | `merged` | `archived`), `snippet_count`, `first_seen_at`, `last_seen_at`, `trend_wow_pct`, linked `themes` via `observation_themes` (`M:N`).
- **Lookback Window:** Free tier displays/clusters Observations within rolling 90 days; Enterprise covers full history.

#### `F-04.5` Verbatim Snippet Extraction & Highlighting
- Every Observation links to exact verbatim **Snippets** stored in `observation_snippets` containing:
  - `snippet_text` (exact substring of `translated_text`),
  - `char_start` and `char_end` (0-indexed UTF-16/codepoint character offsets verified so `translated_text[char_start:char_end] == snippet_text`),
  - `original_char_start` / `original_char_end` (when English, identical; when translated, aligned span if available),
  - `sentiment` (`positive` | `negative` | `neutral`).
- In the Feedback Explorer and Observation Detail drawer, the exact `[char_start:char_end]` span is rendered in **bold highlight** (green tint for praise, red tint for issue) directly inside the parent customer feedback text.

#### `F-04.6` Observation Governance & Curation Workflows
- **Rename Observation (`edit_observations`):** Inline edit of `title` and `summary`; sets `is_manually_curated = true` so background auto-naming never overwrites human edits.
- **Add/Remove Linked Themes (`edit_observations`):**
  - Add any active Theme to `observation_themes`.
  - Remove a Theme ONLY if remaining linked theme count `>= 1`. Attempting to remove the last linked theme is rejected at both PostgreSQL trigger/constraint level AND FastAPI service layer with `422 Unprocessable Entity` (`OBSERVATION_MIN_ONE_THEME_REQUIRED`).
- **Remove Snippet (`manage_observations`):**
  - Detaches the selected `observation_snippets` row (`removed_at = NOW()`, `removed_by = user_id`, `do_not_reassign = true`).
  - **Strict Non-Reassignment Invariant:** Background clustering workers MUST check `do_not_reassign = true` on removed snippets so the snippet is **never** silently re-clustered into another Observation. Decrements `snippet_count` atomically and logs to `audit_logs`.
- **Merge Observations (`manage_observations`, Irreversible):**
  - User selects 1..N `source_observation_ids` and 1 `target_observation_id`.
  - **Confirmation Modal:** Explicitly warns *"Merging is permanent and cannot be undone. All N snippets and linked themes will move into '[Target Title]'."* Requires typing `"MERGE"` or checking explicit irreversibility acknowledgment.
  - **Atomic Execution (Single PostgreSQL Transaction):**
    1. Re-points all active `observation_snippets` from sources to target (avoiding duplicate `(target_id, feedback_id, char_start, char_end)`).
    2. Unions `observation_themes` from sources into target (`ON CONFLICT DO NOTHING`).
    3. Marks source observations `status = 'merged'`, `merged_into_observation_id = target_id`.
    4. Recomputes target `snippet_count`, `first_seen_at`, `last_seen_at`, and ChromaDB centroid embedding.
    5. Inserts immutable record into `observation_merge_history` AND `audit_logs`.
    6. Redirects any saved links/references pointing to a merged source observation ID via `301`/metadata pointer to `target_id`.

---

### Domain F-05: CX Analytical Engine, Proprietary Metrics & Anomaly Detection

#### `F-05.1` Core CX Metrics Suite
- **NPS:** Computed on records where `data_type = 'nps'` and `score IS NOT NULL` (`0..10`): `%Promoters (9–10) - %Detractors (0–6)`, range `-100.0` to `+100.0`.
- **CSAT:** Computed on records where `data_type = 'csat'` and `score IS NOT NULL` (top-2-box: `>= 4` on 1–5 scale, or `>= 6` on 1–7 scale): `(Satisfied / N) * 100`, range `0.0%` to `100.0%`.
- **CES:** Computed on records where `data_type = 'ces'` and `score IS NOT NULL` (1–7 scale, favorable `>= 5`): reports both `% Low-Effort` (`0..100%`) and `Mean CES` (`1.0..7.0`).
- **Average Score:** Arithmetic mean $\frac{1}{N}\sum s_i$.
  - **Single Data-Type Guardrail (Non-Negotiable):** If the active filter matches `> 1` distinct `data_type` values (or `data_type` is not explicitly constrained to a single type with uniform `[score_scale_min, score_scale_max]`), the API rejects with `422 Unprocessable Entity` (`SINGLE_DATA_TYPE_REQUIRED`) and the UI renders an inline Data Type picker prompt explaining why mixing e.g. 0–10 NPS and 1–5 App Store stars distorts Average Score.
- **Response Volume:** Distinct count of non-duplicate `feedback_items` matching filter, with breakdown of `with_text_count` vs `score_only_count`.

#### `F-05.2` Proprietary Sentiment Metrics
- **Net Sentiment:** `((positive_mentions / total_mentions) - (negative_mentions / total_mentions)) * 100`, scale `-100.0` to `+100.0` (computed across `feedback_theme_mentions` matching active filters).
- **Sentiment Distribution:** Exact percentages `% Positive`, `% Neutral`, `% Negative` summing to `100.0%`.
- **Positivity Index:** `(positive_mentions / total_mentions) * 100`, scale `0.0` to `100.0`.
- **Negativity Index:** `(negative_mentions / total_mentions) * 100`, scale `0.0` to `100.0`.
- **Identity Invariant:** `Net Sentiment == Positivity Index - Negativity Index` to machine precision.

#### `F-05.3` Period-over-Period (PoP) Comparison Engine
- Supported comparison modes: `previous_period` (auto-matched equal duration), `wow` (Week-over-Week), `mom` (Month-over-Month), `qoq` (Quarter-over-Quarter), `yoy` (Year-over-Year), `custom` (explicit `compare_date_from` / `compare_date_to`).
- Returns `current_value`, `previous_value`, `absolute_delta`, `relative_pct_change`, `is_statistically_significant` (two-proportion z-test / Welch's t-test at $\alpha = 0.05$), and `p_value`.

#### `F-05.4` Impact Analysis Engine (Enterprise)
- Decomposes **NPS**, **Net Sentiment**, or **Average Score** into exact per-theme **Positive Impact (Gained Points)** and **Negative Impact (Lost Points)**.
- **200-Point Scale Decomposition (NPS & Net Sentiment):**
  - Positive mentions of a theme push the metric up from `-100`; negative mentions pull it down from `+100`.
  - Dual-sentiment themes (e.g., `"Delivery"` praised by some, criticized by others) are evaluated **independently** — never canceled out — yielding both `positive_impact > 0` and `negative_impact < 0`.
  - Exact conservation invariant: `sum(|positive_impacts|) + sum(|negative_impacts|) == 200.0` (including explicit `neutral_baseline` / `passive_baseline` and `unthemed_residual` accounting buckets).
- **Average Score Decomposition:** Enforces the same Single Data-Type Guardrail (`SINGLE_DATA_TYPE_REQUIRED`); decomposes `[S_min, S_max]` range so `sum(|positive_impacts|) + sum(|negative_impacts|) == (S_max - S_min)`.
- **Period-over-Period Impact Comparison:** Computes `positive_impact_delta` and `negative_impact_delta` per theme so teams immediately see *"Which exact theme caused NPS to drop -6.4 points this month?"*
- **UI Actions:** Ranked diverging horizontal bar chart (green bars extending right, red bars extending left), toggle sort by *Total Magnitude*, *Biggest Drag (Negative)*, *Biggest Driver (Positive)*, or *Biggest PoP Drop*; clicking any bar opens Feedback Explorer pre-filtered to `(theme_id, sentiment)`.

#### `F-05.5` Real-Time Statistical Anomaly Detection (Enterprise)
- Evaluates rolling daily/hourly time-series across:
  1. Theme mention volume spikes (`theme_volume_spike`),
  2. Theme negative sentiment surges (`theme_negativity_spike`),
  3. Core metric drops (`metric_drop` for NPS, CSAT, Net Sentiment).
- Uses seasonal baseline + EWMA / modified Z-score with minimum volume guard (`n >= 15` mentions in window) to suppress noisy low-volume alerts.
- Assigns severity (`low` $|z| \in [2.5, 3.0)$, `medium` $[3.0, 4.0)$, `high` $[4.0, 5.0)$, `critical` $\ge 5.0$), stores in `anomalies`, triggers configured `F-09.2` workflow alerts, and supports UI actions: **Acknowledge**, **Investigate in Lyra Agent**, **Create Jira/Linear Ticket**, and **Dismiss (Mark Expected)**.

---

### Domain F-06: Agentic CX Layer

#### `F-06.1` Spaces (Team/Product/Region Scoped Workspaces)
- A **Space** defines a named CX lens (e.g., *"Mobile App — EU"*, *"Checkout & Payments"*, *"Enterprise Support"*) configured via deterministic `space_rules` (any combination of `data_source_ids`, `data_types`, `theme_ids`, `category_ids`, and `attribute` predicates such as `country IN ['DE','FR','UK']` or `app_platform = 'iOS'`).
- Governs 4 subsystems simultaneously:
  1. **Default Filter Scope** in Feedback Explorer & Analytics when Space is selected.
  2. **Autonomous Proactive Insights** — each active Space generates its own weekly/quarterly Stories.
  3. **Lyra Agent Context** — queries inside a Space strictly scope tool calls to that Space's data.
  4. **Data-Level Access Control** — `space_members` can restrict specific users/roles to see ONLY assigned Spaces (enforced via PostgreSQL RLS and ChromaDB metadata filtering).

#### `F-06.2` Proactive Insights & Stories (Enterprise)
- Autonomous scheduled background agent (triggered via `pg_cron` -> `job_queue`) that scans every active Space and publishes 4 distinct Story types to the Homepage:
  1. **`top_issues` (Weekly):** Evaluates complete prior Mon–Sun UTC window vs. preceding Mon–Sun week; ranks highest-volume and highest-impact negative Observations.
  2. **`top_praises` (Weekly):** Evaluates complete prior Mon–Sun UTC window vs. preceding Mon–Sun week; ranks highest-volume and highest-impact positive Observations.
  3. **`growing_issues` (Weekly):** Evaluates Mon–Sun WoW rising negative velocity (requiring both high relative % growth AND meaningful absolute volume delta to filter noise).
  4. **`feature_requests` (Quarterly):** Synthesizes recurring product enhancement & missing-capability demand across the completed quarter (Q1–Q4) using dedicated feature-request classification + Observation clustering.
- **Mandatory 4-Section Anatomy of Every Story:**
  1. **Executive Summary:** 2–4 concise grounded sentences highlighting headline shift, primary driver, and business impact.
  2. **Related Observations:** Ranked list of 3–7 linked Observations with volume, WoW/QoQ delta badge, and theme chips.
  3. **Quantified Metrics & Charts:** Embedded structured chart specs (trend line, volume bar, or impact delta) derived strictly from `daily_metric_rollups` / `daily_theme_rollups`.
  4. **Verbatim Customer Quotes:** 3–8 diverse, deduplicated, clickable customer quotes verified directly from `observation_snippets` (clicking opens parent feedback item in slide-over drawer).
- **UI Actions:** Space switcher, Story period archive selector, bookmark/pin Story, **"Ask Lyra to dig deeper"** one-click handoff into Lyra Agent with Story context pre-loaded, share to Slack/Email, export PDF.

#### `F-06.3` Lyra Agent (Conversational CX Copilot)
- **Strict Grounding Architecture:** Lyra Agent NEVER answers analytical questions by stuffing unindexed raw text into an LLM prompt. Every analytical claim is produced via deterministic tool calls querying structured signals (`Themes`, `Observations`, `Metrics`, `Impact Analysis`, `Anomalies`, `Verified Snippets`).
- **Diagnostic Capabilities:**
  - Diagnose NPS, CSAT, CES, or Net Sentiment shifts across any segment/time range.
  - Identify top churn drivers, product bugs, return reasons, and regional/platform disparities.
  - Multi-turn conversational follow-ups maintaining filter & Space memory.
  - Task delegation (e.g., *"Draft a weekly executive summary for the Checkout Space and push top 2 bugs to Jira"* — requires confirmation before executing `act` side effects).
- **Shareable Interactive Artifacts:** Lyra Agent emits structured `lyra_artifacts` (`chart_spec`, `impact_table`, `executive_brief`, `observation_comparison`) rendered interactively in a split pane alongside chat, with one-click **Add to Dashboard**, **Copy Internal Link**, **Create External Share Link**, or **Export PDF/CSV**.
- **Strict Citation Verification:** Every metric number carries a tooltip showing the exact tool query & sample size ($N$); every customer quote is rendered as a clickable citation pill `[Q1]` verified against `observation_snippets.id` before tokens stream to the client.
- **Slack & Microsoft Teams Bot Integration:** Mention `@Lyra` in Slack/Teams channels to ask grounded CX questions and receive formatted Block Kit / Adaptive Card answers with chart snapshots and deep links back to the platform.

#### `F-06.4` MCP (Model Context Protocol) Server (Enterprise)
- Standards-compliant MCP server mounted inside FastAPI supporting **Streamable HTTP** and **SSE** transports at `/mcp/v1`.
- Authenticated via OAuth2 Bearer tokens or scoped Organization API Keys enforcing `mcp_read` and `mcp_act` scopes plus Space-level RLS.
- Exposes 7 canonical structured CX tools (`list_spaces`, `get_metrics`, `run_impact_analysis`, `search_observations`, `get_verbatim_quotes`, `summarize_theme`, `create_external_ticket`) consumable natively by Claude Desktop, ChatGPT Connectors, and enterprise AI agents.
- Every tool invocation is logged immutably in `mcp_audit_logs` (actor, token ID, tool name, sanitized parameters, rows returned, latency, status).

---

### Domain F-07: Exploration, Search & Instant AI Summarization

#### `F-07.1` Unified Filter Bar & Boolean Query DSL
- Single canonical Filter DSL shared across Feedback Explorer, Analytics, Impact Analysis, Dashboards, Spaces, and Lyra Agent.
- Filter facets: `date_range` (presets + custom UTC/org-timezone dates), `space_id`, `channels`, `data_source_ids`, `data_types`, `category_ids`, `theme_ids`, `observation_ids`, `sentiments` (`positive`, `neutral`, `negative`), `score_range` (`min..max`), `languages`, `has_text`, and arbitrary `attributes` predicates (`eq`, `neq`, `in`, `not_in`, `gt`, `gte`, `lt`, `lte`, `contains`, `exists`).
- Text Query DSL: Supports exact phrases (`"checkout crash"`), boolean operators (`AND`, `OR`, `NOT`), grouping parentheses (`("apple pay" OR "paypal") AND NOT "refund"`), and wildcard prefix matching.

#### `F-07.2` Hybrid Semantic & Full-Text Search
- Toggleable search mode in Feedback Explorer:
  - **Keyword Mode (Free & Enterprise):** PostgreSQL `tsvector` + `pg_trgm` full-text/fuzzy search with boolean DSL.
  - **Semantic / Hybrid Mode (Enterprise):** Embeds query with `BAAI/bge-m3`, retrieves top-K dense matches from tenant ChromaDB collection pre-filtered by metadata, fuses ranks with PostgreSQL full-text results via Reciprocal Rank Fusion (RRF), and verifies final rows through PostgreSQL RLS.

#### `F-07.3` Feedback Feed & Slide-Over Inspector
- Cursor-paginated virtualized list displaying: Source icon + channel badge, score pill (e.g., `NPS 2 — Detractor`), timestamp, customer attributes chips, full text with **bold highlighted verbatim snippets**, and Theme + ABSA sentiment pills.
- Clicking any snippet or Observation badge opens the **Slide-Over Observation Detail Panel** (summary, trend sparkline, theme tags, sibling snippets, and curation controls for `edit_observations`/`manage_observations` users).
- Includes **"Original / English"** language toggle and **"Reveal PII"** button (visible only to `view_pii` users when vault mode is enabled).

#### `F-07.4` Instant Click-to-Generate AI Summaries (Enterprise)
- Single **"Summarize View"** button in Feedback Explorer synthesizes the exact active filtered cohort (up to 100,000 matching items via structured Observation + Theme aggregation, NOT naive raw text stuffing) into:
  - Headline Key Takeaways (3–5 bullets),
  - Top Issues & Praises Breakdown,
  - Clickable Verified Verbatim Quotes.
- Streams live via Server-Sent Events (SSE) and allows saving directly as a Shareable Artifact.

---

### Domain F-08: Reporting, Dashboards, Sharing & Exports

#### `F-08.1` Custom Report Builder
- Supported visualization types:
  1. `line_trend` / `area_trend` (NPS, CSAT, CES, Net Sentiment, Volume over hour/day/week/month/quarter),
  2. `stacked_bar` / `grouped_bar` (Sentiment distribution or volume split by Theme, Channel, or Custom Attribute),
  3. `diverging_impact` (Enterprise Impact Analysis positive/negative bars with PoP markers),
  4. `kpi_scorecard` (Big number + PoP delta + statistical significance dot + sparkline),
  5. `sentiment_distribution` (100% horizontal stacked Pos/Neu/Neg breakdown),
  6. `theme_table` / `observation_table` (Sortable multi-column data table with inline sentiment bars and drill-down links).
- Save, duplicate, version, and embed any Report into one or more Dashboards.

#### `F-08.2` Multi-Widget Drag-and-Drop Dashboards
- 12-column responsive drag-and-drop grid (`react-grid-layout`) with resizable widgets.
- **Global Dashboard Filter Override:** Applying a date range, Space, or customer segment at the top of a Dashboard dynamically propagates down to all non-pinned widgets simultaneously.
- Supports live refresh triggers via Supabase Realtime when new batch imports or hourly rollups complete.

#### `F-08.3` Internal & External Sharing
- **Internal Sharing:** Copy deep link preserving role/Space RBAC; set dashboard visibility (`private`, `space_members`, `organization`).
- **External Read-Only Share Links (Enterprise, `share_externally`):** Generates cryptographically random 256-bit token stored hashed in `share_links`, scoped to a single Report, Dashboard, or Lyra Artifact with optional `expires_at` and optional passcode (bcrypt-hashed).
  - **Strict Privacy Guarantee:** External share views ALWAYS strip raw PII vault access, strip customer email/author IDs, and enforce read-only access (zero curation/mutation controls).

#### `F-08.4` CSV & PDF Exports
- **CSV Export (`export_data`):** Async worker streams filtered feedback or aggregated report table rows to a gzipped CSV in Supabase Storage `exports/{org_id}/{job_id}.csv` and emits a 15-minute signed download URL (Free tier capped at 1,000 rows; Enterprise up to 500,000 rows per job).
- **PDF Export (Enterprise, `export_data`):** Python WeasyPrint worker renders high-resolution vector charts (SVG from ECharts/server-side Python plotting), executive KPIs, Impact Analysis tables, and cited quotes into branded multi-page PDF stored in Supabase Storage with 15-minute signed URL.

---

### Domain F-09: Workflows, Digests & Automations (Enterprise)

#### `F-09.1` Scheduled Report & Story Digests
- Cron schedules executed via Supabase `pg_cron` -> `job_queue`: Daily, Weekly (configurable day/hour in org timezone), Monthly, Quarterly.
- Delivery targets: Email (HTML executive digest + optional PDF attachment), Slack (Block Kit via Slack Bot OAuth), Microsoft Teams (Adaptive Card via Webhook/Bot).

#### `F-09.2` Anomaly & Threshold Alerting Rules
- Trigger types:
  - `anomaly_detected` (filter by Space, Theme/Category, minimum severity `medium|high|critical`),
  - `metric_threshold` (e.g., `NPS < 30` or `Net Sentiment drops > 10 pts WoW` with minimum sample size `N >= 25`),
  - `theme_volume_threshold` (e.g., `Theme = 'App Crashes' AND sentiment = 'negative' count > 50 in 24h`).
- Cooldown window (`cooldown_minutes`, default 360) prevents alert storms on sustained spikes.

#### `F-09.3` Issue Tracker & Outbound Webhook Actions
- **Jira & Linear Integration:** One-click manual escalation (from Observation/Anomaly/Lyra Agent) OR automated workflow trigger creating a Jira Issue or Linear Ticket pre-filled with Observation title, AI summary, impact score, volume trend, deep link, and 3 verified anonymized customer quotes. Stores external ticket key/URL back on the Observation/Anomaly.
- **Outbound Webhooks:** Sends JSON event payloads (`anomaly.triggered`, `story.published`, `threshold.breached`, `observation.merged`) signed with `X-Chattermill-Signature: sha256=...`, with exponential backoff retry (up to 5 attempts) and dead-letter logging in `workflow_runs`.

---

### Domain F-10: Enterprise Security, RBAC, Compliance & AI Governance

#### `F-10.1` Multi-Tenant Organizations, SSO & 2FA/MFA
- Full tenant isolation keyed by `organization_id` across Supabase Auth, PostgreSQL RLS, Supabase Storage bucket prefixes, and per-org ChromaDB collections.
- Enterprise SSO via Supabase Auth Enterprise SAML 2.0 / OIDC (Okta, Microsoft Entra ID, Google Workspace, OneLogin) with verified domain routing and Just-in-Time (JIT) user provisioning mapped to default role.
- TOTP 2FA/MFA via Supabase Auth MFA APIs; Enterprise admins can enforce `require_mfa = true` organization-wide (blocking API access until enrolled).

#### `F-10.2` Granular RBAC & Data-Level Permissions
- 4 built-in system roles (`owner`, `admin`, `editor`, `viewer`) + unlimited Enterprise Custom Roles built from the 21 canonical permissions in Section 2.
- Data-level ACLs: Assign a user or role to specific `space_ids` and/or `data_source_ids`; unauthorized records are invisible across Feedback Explorer, Analytics, Rollups, Lyra Agent, Proactive Stories, Exports, and MCP queries.

#### `F-10.3` GDPR / CCPA Cascade Right-to-Erasure
- Accepts erasure request by `author_external_id`, `customer_email_hash`, or explicit `feedback_ids`.
- Executes deterministic multi-store cascade job (`gdpr_erasure`):
  1. Hard-deletes matching rows from `feedback_items` (cascading `feedback_translations`, `feedback_pii_redactions`, `feedback_attributes`, `feedback_theme_mentions`, `observation_snippets`).
  2. Hard-deletes corresponding vector IDs from all 3 tenant ChromaDB collections (`org_{id}_snippets`, `org_{id}_feedback`, `org_{id}_observations` recompute).
  3. Purges any raw audio/CSV rows referencing the subject in Supabase Storage where applicable.
  4. Recomputes affected `daily_metric_rollups`, `daily_theme_rollups`, `impact_analysis_cache`, and `observations.snippet_count`.
  5. Writes tamper-evident erasure receipt (`items_deleted_pg`, `vectors_deleted_chroma`, `completed_at`, `verification_hash`) into `gdpr_deletion_requests` and `audit_logs`.

#### `F-10.4` Immutable Audit Logs
- Append-only `audit_logs` table (RLS blocks `UPDATE` and `DELETE` for all non-maintenance roles) recording `actor_id`, `actor_type` (`user`|`api_key`|`system`|`mcp`), `action`, `resource_type`, `resource_id`, `before_state`, `after_state`, `ip_address`, `user_agent`, `created_at`.

#### `F-10.5` Insight & AI Governance (ISO 42001 / EU AI Act Alignment)
- **Zero Cross-Tenant Training Guarantee:** Customer feedback, embeddings, custom themes, and Observations are strictly tenant-isolated; outbound LLM calls enforce zero-data-retention (ZDR) enterprise endpoints and never feed one tenant's data into another tenant's model or vector collection.
- **Model & Prompt Versioning:** Every `feedback_theme_mentions`, `observation_snippets`, `proactive_stories`, and `lyra_messages` row records exact `taxonomy_version_id`, `model_identifier`, and `prompt_version_id`.
- **Taxonomy Drift & Human-in-the-Loop Telemetry:** Tracks human override rates (theme edits, removed snippets, merges) per taxonomy version to surface accuracy drift in the Governance Console.
