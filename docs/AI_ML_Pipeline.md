# Lyra AI & Lyra Agent ML/NLP Specification (`AI_ML_Pipeline.md`)

> **Document Scope:** Complete algorithmic, mathematical, and architectural specification of the **Lyra AI Core Intelligence** ingestion/NLP pipeline, **CX Analytical & Impact Analysis** engine, **Statistical Anomaly Detection**, **Proactive Insights ("Stories")** autonomous agent, **Lyra Agent** conversational RAG copilot with deterministic anti-hallucination verification, and **AI Governance** controls.
>
> **Cross-References:** [features.md](./features.md) | [Architecture.md](./Architecture.md) | [Database_Schema.md](./Database_Schema.md) | [API_Contract.md](./API_Contract.md) | [Verification_Audit_QA.md](./Verification_Audit_QA.md)

---

## 1. End-to-End Ingestion & Lyra AI NLP Pipeline

```mermaid
flowchart LR
    Raw["Raw Feedback / Audio"] --> S1["Stage 1: Dedup & Normalization"]
    S1 --> S2["Stage 2: Audio STT (Call Transcripts)"]
    S2 --> S3["Stage 3: PII Detection & Redaction (STRICT PRE-LLM GATE)"]
    S3 --> S4["Stage 4: 100+ Language Detection & Translation"]
    S4 --> S5["Stage 5: Hybrid Taxonomy + ABSA Classification"]
    S5 --> S6["Stage 6: Snippet Extraction, BAAI/bge-m3 Embedding & Observation Clustering"]
    S6 --> PG[("Supabase PostgreSQL")]
    S6 --> Chroma[("ChromaDB Tenant Collections")]
```

### Stage 1: Normalization & Exact + Fuzzy Deduplication (`F-03.1`, `F-03.2`)
1. **Exact Deduplication:**
   - Compute `content_hash = sha256(f"{org_id}|{data_source_id}|{external_id or normalized_core}|{date_utc_day}")`.
   - Insert with `ON CONFLICT (organization_id, data_source_id, content_hash, created_at) DO NOTHING`; exact duplicates skip quota increment and downstream NLP.
2. **Text Normalization:**
   - Apply Unicode NFKC normalization, strip HTML/XML tags while preserving sentence boundaries (`<br>`, `</p>` -> `\n`), strip email reply quotes (`/^>.*$/m`, `/^On .+ wrote:[\s\S]*$/m`) and mobile signatures (`Sent from my iPhone`), replace raw URLs with `[URL]`, collapse consecutive whitespace, and compress extreme character elongation (`/(.)\1{3,}/ -> \1\1`, e.g., `"sooooo"` -> `"soo"` while keeping `"!!!"` intensity cues).
   - Score-only items (`text IS NULL OR trim(text) = ''` with non-null `score`) persist with `has_text = FALSE`, `processing_status = 'completed'`, skip Stages 3–6, and flow directly into `daily_metric_rollups`.
3. **Fuzzy Near-Deduplication (Post-Embedding Check):**
   - For items sharing the same `author_external_id` within a 24-hour sliding window (`created_at - 24h` to `created_at`), query `org_{hex}_feedback` in ChromaDB; if `cosine_similarity >= 0.97`, mark `is_duplicate = TRUE`, `duplicate_of_id = parent_id`, exclude from default rollups/counts.

### Stage 2: Speech-to-Text Audio Transcription (`F-02.5`)
- Triggered when `data_type = 'call_transcript'` and `audio_storage_path IS NOT NULL` (raw transcript absent).
- Worker streams audio from private Supabase Storage (`audio-raw/{org_id}/{feedback_id}`) into Python `faster-whisper` (`large-v3-turbo`, int8/float16 quantized) with VAD silence filtering and lightweight speaker diarization (`pyannote` / stereo dual-channel split for telephony).
- Formats utterances as `[Customer]: ...` / `[Agent]: ...`. Full diarized transcript is stored post-PII redaction for explorer inspection; **ABSA & Snippet extraction target `[Customer]` turns exclusively** so polite agent scripts (*"Thank you for calling, have a wonderful day!"*) never contaminate customer sentiment metrics.

### Stage 3: Automated PII Detection & Redaction (`F-03.4` — Mandatory Pre-LLM / Pre-Embedding Gate)
- **Strict Invariant:** Executed **100% locally in Python inside the worker container** BEFORE any external translation call, external LLM call, or ChromaDB vector embedding.
- **Hybrid Detection Engine:**
  1. `presidio-analyzer` backed by multilingual `spacy` NER pipelines (`xx_ent_wiki_sm` + `en_core_web_lg` for English) detecting `PERSON`, `LOCATION` (street addresses), `DATE_TIME` (DOB contexts), `NRP`.
  2. Deterministic high-precision regex + checksum validators:
     - `EMAIL_ADDRESS` (RFC 5322 pattern)
     - `PHONE_NUMBER` (E.164 & national formats via Python `phonenumbers` library)
     - `CREDIT_CARD` (13–19 digits passing **Luhn checksum verification**)
     - `US_SSN` (`\b(?!000|666|9\d{2})\d{3}-(?!00)\d{2}-(?!0000)\d{4}\b`)
     - `IBAN_CODE` (ISO 13616 MOD-97 checksum verified)
     - `IP_ADDRESS` (IPv4/IPv6)
  3. **Allowlist Filter:** Entities matching `organizations.pii_allowlist` (case-insensitive brand/product terms) are suppressed before masking.
- **Masking & Vaulting:**
  - Replaces each span with deterministic indexed tokens (`[REDACTED_EMAIL_1]`, `[REDACTED_PERSON_1]`, `[REDACTED_PHONE_1]`, `[REDACTED_CARD_1]`, `[REDACTED_SSN_1]`, `[REDACTED_ADDRESS_1]`).
  - If `organizations.pii_mode == 'irreversible_mask'` (all Free orgs + default Enterprise): stores span metadata with `encrypted_original_value = NULL` and discards original substrings from RAM.
  - If `organizations.pii_mode == 'reversible_vault'` (Enterprise opt-in): encrypts original span with tenant Vault key (`pgsodium` AEAD) into `feedback_pii_redactions`.

### Stage 4: 100+ Language Auto-Detection & Automatic English Translation (`F-03.3`)
- Detects language via Python `lingua-py` + `fasttext-langdetect` ensemble covering 100+ ISO 639-1/639-3 languages (`detected_language`, `language_confidence`).
- If `detected_language != 'en'` (and `language_confidence >= 0.65`, or non-ASCII script detected):
  - Calls tenant-isolated ZDR translation model via `ModelRouter` with explicit instruction: *Preserve `[REDACTED_*]` placeholders verbatim; preserve emotional intensity and negation; do not summarize.*
  - Persists both PII-redacted `original_text` and English `translated_text` in `feedback_translations`, and sets `feedback_items.normalized_text = translated_text`.

### Stage 5: Hybrid Multi-Label Taxonomy & Aspect-Based Sentiment Analysis (`F-04.1`, `F-04.2`, `F-04.3`)
Pure LLM zero-shot tagging suffers from longitudinal label drift and high token cost at millions of items. Lyra AI implements a **3-Tier Deterministic-First Hybrid Cascade**:

1. **Tier A — Custom `theme_rules` Evaluator (Deterministic, < 2ms/item):**
   - Evaluates active Enterprise `theme_rules` (`boolean_expression` AST match + `regex_exclude` filter + cosine similarity against `positive_examples` vs `negative_examples` embeddings exceeding `min_similarity_threshold`).
   - Tags matched custom themes with `assignment_source = 'custom_rule'` and routes the matched clause into Tier B for aspect sentiment scoring.
2. **Tier B — Calibrated Local Specialist Classifiers (Fast & Drift-Free, ~12ms/item batched):**
   - **Theme Recall & Multi-Label Scoring:** Encodes `normalized_text` (and sentence-level clauses via `spacy` dependency splitter) using pinned `BAAI/bge-m3` (1024-d). Computes calibrated probabilities $p(t \mid x)$ against active `taxonomy_versions` theme prototypes / lightweight fine-tuned linear/MLP classification head (`scikit-learn` / PyTorch ONNX runtime).
     - High-confidence accept: $p(t \mid x) \ge \tau_{\text{high}}$ (`0.75`).
     - Reject: $p(t \mid x) < \tau_{\text{low}}$ (`0.35`).
     - Borderline band (`0.35 <= p < 0.75`): routed to Tier C LLM disambiguator.
   - **Aspect-Based Sentiment Model (ABSA):** For each candidate `(clause_text, theme_name, theme_description)`, runs a pinned local DeBERTa-v3 ABSA cross-encoder (`aspect-sentiment` 3-class head: `positive`, `neutral`, `negative` + continuous polarity score $s \in [-1, +1]$) with temperature-scaled probability calibration.
3. **Tier C — LLM-Assisted Reasoning Fallback (Structured JSON, `temperature = 0.0`):**
   - Invoked ONLY when: (a) borderline theme confidence $p \in [0.35, 0.75)$, (b) bespoke Enterprise theme with `< 50` labeled anchors, (c) multi-clause contrastive markers (`"however"`, `"although"`, `"but"`, `"except"`) with ambiguous aspect binding, or (d) ABSA confidence `< 0.70`.
   - Prompt pinned to `ai_model_prompts(prompt_key='absa_classifier')`; strict Pydantic v2 JSON schema response validating every returned `theme_id` belongs to the org's active `taxonomy_version_id`.
   - Writes final `(theme_id, sentiment, sentiment_score, confidence, taxonomy_version_id, model_identifier, prompt_version_id)` to `feedback_theme_mentions`.

### Stage 6: Verbatim Snippet Extraction & Incremental Observation Clustering (`F-04.4`, `F-04.5`, `F-04.6`)
1. **Verbatim Span Extraction (`observation_snippets`):**
   - For every non-neutral (`positive` or `negative`) theme mention (and actionable neutral feature requests), extracts the minimal self-contained clause expressing the exact issue or praise.
   - **Exact Character-Offset Verification Invariant:**
     - Computes `(char_start, char_end)` in `normalized_text` via exact substring search (falling back to normalized punctuation-tolerant span alignment).
     - **Assertion:** `normalized_text[char_start:char_end] == snippet_text` MUST hold 100% before inserting into `observation_snippets`. Any hallucinated or paraphrased span that does not match a literal substring of `normalized_text` is rejected and replaced by the sentence boundary span from `spacy`.
   - Generates `1024-d` L2-normalized `BAAI/bge-m3` embedding for `snippet_text`.
2. **Online Incremental Observation Assignment (Zero-Drift Streaming):**
   - Queries tenant ChromaDB collection `org_{hex}_observations` with metadata filter `{"observation_type": {"$eq": expected_type}, "status": {"$eq": "active"}}` (`issue` for `negative` mentions, `praise` for `positive` mentions), retrieving top-5 candidate Observations.
   - **Assignment Criterion:** Assign snippet to top candidate $O^*$ iff:
     1. $\text{cosine\_sim}(e_{\text{snippet}}, c_{O^*}) \ge 0.80$, AND
     2. Candidate $O^*$ shares at least 1 linked Theme with the snippet's parent feedback item (OR $\text{cosine\_sim} \ge 0.88$ for cross-theme emerging issues).
   - **Anti-Drift Centroid Update Rule:**
     - For young Observations (`snippet_count < 50`): exact incremental normalized mean centroid $c_{\text{new}} = \frac{n c_{\text{old}} + e}{\|n c_{\text{old}} + e\|_2}$.
     - For mature Observations (`snippet_count >= 50`): damped EMA ($\alpha = 0.02$), $c_{\text{new}} = \frac{(1 - \alpha) c_{\text{old}} + \alpha e}{\|(1 - \alpha) c_{\text{old}} + \alpha e\|_2}$, preventing gradual topic drift over months.
3. **Micro-Batch Discovery of New Observations (`cluster_observations` job):**
   - Unassigned snippets accumulate in a pending pool (respecting `do_not_reassign = FALSE` unconditionally so human-removed snippets NEVER re-enter clustering!).
   - Every 15 minutes (or per 200 unassigned snippets per org), runs **HDBSCAN** (`min_cluster_size = 5`, `min_samples = 3`, `metric = 'euclidean'` on L2-normalized vectors, equivalent to cosine) partitioned by `(primary_theme_id, observation_type)`.
   - For each discovered dense cluster (cohesion mean pairwise cosine $\ge 0.76$):
     - Calls `ai_model_prompts(prompt_key='observation_namer')` with up to 15 representative cluster snippets to synthesize concise `title` (<= 80 chars) and grounded `summary` (1–2 sentences).
     - Inserts active `observations`, links primary + co-occurring themes into `observation_themes` (guaranteeing `>= 1` theme), inserts `observation_snippets`, and upserts centroid into `org_{hex}_observations` and snippets into `org_{hex}_snippets`.

---

## 2. Exact Mathematical & Statistical Specifications

### 2.1 Core & Proprietary CX Metric Formulas (`F-05.1`, `F-05.2`, `F-05.3`)

Let $\mathcal{F}$ be the set of non-duplicate `feedback_items` matching the active `FilterDSL` ($N = |\mathcal{F}|$), and let $\mathcal{M}$ be the set of `feedback_theme_mentions` linked to $\mathcal{F}$ with counts $M_{\text{pos}}, M_{\text{neu}}, M_{\text{neg}}$ and $M_{\text{total}} = M_{\text{pos}} + M_{\text{neu}} + M_{\text{neg}}$.

| Metric | Domain & Precondition | Exact Formula | Range |
| :--- | :--- | :--- | :---: |
| **Response Volume** | All matching $\mathcal{F}$ | $V = |\mathcal{F}|$ (reported with $V_{\text{text}}$ and $V_{\text{score\_only}}$) | $[0, \infty)$ |
| **NPS** | `data_type = 'nps'`, `score IS NOT NULL` ($N_{\text{nps}} > 0$) | $P = \sum \mathbb{I}(s_i \ge 9),\; D = \sum \mathbb{I}(s_i \le 6),\; \text{NPS} = \left(\frac{P - D}{N_{\text{nps}}}\right) \times 100$ | $[-100, +100]$ |
| **CSAT** | `data_type = 'csat'`, `score IS NOT NULL` ($N_{\text{csat}} > 0$) | $\text{Sat} = \sum \mathbb{I}(s_i \ge \tau_{\text{top2}})$ ($\tau=4$ on 1–5; $\tau=6$ on 1–7); $\text{CSAT} = \frac{\text{Sat}}{N_{\text{csat}}} \times 100$ | $[0\%, 100\%]$ |
| **CES** | `data_type = 'ces'`, `score IS NOT NULL` ($N_{\text{ces}} > 0$) | $\text{CES}_{\%} = \frac{\sum \mathbb{I}(s_i \ge 5)}{N_{\text{ces}}} \times 100$; $\text{CES}_{\text{mean}} = \frac{1}{N_{\text{ces}}}\sum s_i$ (1–7 scale) | $[0\%, 100\%]$ / $[1, 7]$ |
| **Average Score** | **STRICT:** Exactly 1 distinct `data_type` & uniform `[S_min, S_max]` (else `422 SINGLE_DATA_TYPE_REQUIRED`) | $\bar{S} = \frac{1}{N_{\text{scored}}} \sum_{i=1}^{N_{\text{scored}}} s_i$ | $[S_{\min}, S_{\max}]$ |
| **Positivity Index** | $M_{\text{total}} > 0$ | $\text{PI} = \frac{M_{\text{pos}}}{M_{\text{total}}} \times 100$ | $[0, 100]$ |
| **Negativity Index** | $M_{\text{total}} > 0$ | $\text{NI} = \frac{M_{\text{neg}}}{M_{\text{total}}} \times 100$ | $[0, 100]$ |
| **Net Sentiment** | $M_{\text{total}} > 0$ | $\text{NS} = \left(\frac{M_{\text{pos}}}{M_{\text{total}}} - \frac{M_{\text{neg}}}{M_{\text{total}}}\right) \times 100 \equiv \text{PI} - \text{NI}$ | $[-100, +100]$ |
| **Sentiment Distribution** | $M_{\text{total}} > 0$ | $\left(\frac{M_{\text{pos}}}{M_{\text{total}}} \cdot 100,\; \frac{M_{\text{neu}}}{M_{\text{total}}} \cdot 100,\; \frac{M_{\text{neg}}}{M_{\text{total}}} \cdot 100\right)$, sum $= 100.0\%$ | $[0\%, 100\%]^3$ |

#### Period-over-Period Statistical Significance (`F-05.3`)
- **For Proportions (CSAT, Positivity/Negativity Index):** Two-proportion two-sided Z-test ($\alpha = 0.05$) using pooled proportion $\hat{p} = \frac{x_1 + x_2}{n_1 + n_2}$, $z = \frac{p_1 - p_2}{\sqrt{\hat{p}(1-\hat{p})(1/n_1 + 1/n_2)}}$.
- **For NPS, Net Sentiment & Average Score:** Welch's two-sample two-sided t-test on per-item scores ($v_i \in \{+100, 0, -100\}$ for NPS/mentions; $s_i$ for Average Score):
  $$t = \frac{\bar{x}_1 - \bar{x}_2}{\sqrt{\frac{s_1^2}{n_1} + \frac{s_2^2}{n_2}}}, \quad \text{significant iff } p < 0.05 \text{ and } \min(n_1, n_2) \ge 20$$

---

### 2.2 Proprietary Impact Analysis Algorithm (`F-05.4` — Exact 200-Point Decomposition)

#### Case A: Net Sentiment Impact Analysis (200-Point Scale)
Let all active themes be $t \in \mathcal{T}$, with mention counts $(m_{t,\text{pos}}, m_{t,\text{neu}}, m_{t,\text{neg}})$ and totals $M_{\text{pos}} = \sum_t m_{t,\text{pos}}$, $M_{\text{neu}} = \sum_t m_{t,\text{neu}}$, $M_{\text{neg}} = \sum_t m_{t,\text{neg}}$, $M_{\text{total}} = M_{\text{pos}} + M_{\text{neu}} + M_{\text{neg}} > 0$.

1. **Per-Theme Independent Polar Impacts:**
   $$I_t^+ = +\frac{200 \cdot m_{t,\text{pos}}}{M_{\text{total}}} \ge 0 \quad (\text{Gained points above floor } -100)$$
   $$I_t^- = -\frac{200 \cdot m_{t,\text{neg}}}{M_{\text{total}}} \le 0 \quad (\text{Lost points below ceiling } +100)$$
2. **Neutral Baseline Residual (for neutral mentions sitting at midpoint $0$):**
   $$I_{\text{neutral}}^+ = +\frac{100 \cdot M_{\text{neu}}}{M_{\text{total}}}, \qquad I_{\text{neutral}}^- = -\frac{100 \cdot M_{\text{neu}}}{M_{\text{total}}}$$
3. **Closed-Form Verification Proofs:**
   - **200-Point Conservation Invariant:**
     $$\left(\sum_{t \in \mathcal{T}} |I_t^+| + |I_{\text{neutral}}^+|\right) + \left(\sum_{t \in \mathcal{T}} |I_t^-| + |I_{\text{neutral}}^-|\right) = \frac{200 M_{\text{pos}} + 100 M_{\text{neu}} + 200 M_{\text{neg}} + 100 M_{\text{neu}}}{M_{\text{total}}} = \mathbf{200.0000}$$
   - **Exact Reconstruction from Ceiling & Floor:**
     $$+100 + \sum_{t \in \mathcal{T}} I_t^- + I_{\text{neutral}}^- = 100 - \frac{200 M_{\text{neg}} + 100 M_{\text{neu}}}{M_{\text{total}}} = 100 \cdot \frac{M_{\text{pos}} - M_{\text{neg}}}{M_{\text{total}}} = \mathbf{\text{Net Sentiment}}$$
     $$-100 + \sum_{t \in \mathcal{T}} I_t^+ + I_{\text{neutral}}^+ = -100 + \frac{200 M_{\text{pos}} + 100 M_{\text{neu}}}{M_{\text{total}}} = 100 \cdot \frac{M_{\text{pos}} - M_{\text{neg}}}{M_{\text{total}}} = \mathbf{\text{Net Sentiment}}$$
   - **Dual-Sentiment Independence:** A theme mentioned positively 30 times and negatively 20 times never nets out; both $I_t^+$ and $I_t^-$ are emitted and plotted independently on the diverging bar chart.

#### Case B: NPS Impact Analysis (200-Point Scale with Multi-Theme Fractional Attribution)
Let $N$ be the total matching NPS responses ($P$ Promoters with $v_i = +100$, $Pa$ Passives with $v_i = 0$, $D$ Detractors with $v_i = -100$).
For each response $i \in \{1..N\}$, let $T_i^+$ be the set of positive theme mentions, $T_i^-$ be negative theme mentions, and $T_i$ be all theme mentions on response $i$:
1. **Promoter Attribution ($v_i = +100$, total gained weight $= 1$ unit $= +200/N$ pts):**
   - Effective attribution set $A_i^+ = T_i^+$ if $|T_i^+| > 0$, else $T_i$ if $|T_i| > 0$, else $\emptyset$.
   - If $|A_i^+| > 0$, add fractional weight $w_{i,t}^+ = \frac{1}{|A_i^+|}$ to each $t \in A_i^+$ (stored additively in `daily_theme_rollups.nps_pos_weight_sum`).
   - If $A_i^+ = \emptyset$ (score-only or unthemed Promoter), increment `unthemed_promoter_count`.
2. **Detractor Attribution ($v_i = -100$, total lost weight $= 1$ unit $= -200/N$ pts):**
   - Effective attribution set $A_i^- = T_i^-$ if $|T_i^-| > 0$, else $T_i$ if $|T_i| > 0$, else $\emptyset$.
   - If $|A_i^-| > 0$, add fractional weight $w_{i,t}^- = \frac{1}{|A_i^-|}$ to each $t \in A_i^-$ (stored additively in `daily_theme_rollups.nps_neg_weight_sum`).
   - If $A_i^- = \emptyset$, increment `unthemed_detractor_count`.
3. **Final NPS Impact Points per Theme & Residuals:**
   $$I_t^+ = +\frac{200}{N} \sum_{i \in \text{Promoters}} w_{i,t}^+, \qquad I_t^- = -\frac{200}{N} \sum_{i \in \text{Detractors}} w_{i,t}^-$$
   $$I_{\text{unthemed}}^+ = +\frac{200 \cdot P_{\text{unthemed}}}{N}, \qquad I_{\text{unthemed}}^- = -\frac{200 \cdot D_{\text{unthemed}}}{N}$$
   $$I_{\text{passive}}^+ = +\frac{100 \cdot Pa}{N}, \qquad I_{\text{passive}}^- = -\frac{100 \cdot Pa}{N}$$
4. **Closed-Form Verification Proof:**
   - $\sum_t |I_t^+| + |I_{\text{unthemed}}^+| + |I_{\text{passive}}^+| = \frac{200 P + 100 Pa}{N} = \text{NPS} + 100$
   - $\sum_t |I_t^-| + |I_{\text{unthemed}}^-| + |I_{\text{passive}}^-| = \frac{200 D + 100 Pa}{N} = 100 - \text{NPS}$
   - Total Conservation Sum: $(\text{NPS} + 100) + (100 - \text{NPS}) = \mathbf{200.0000}$ ALWAYS!

#### Case C: Average Score Impact Analysis (Scale $[S_{\min}, S_{\max}]$, Range $R = S_{\max} - S_{\min}$)
Enforces `SINGLE_DATA_TYPE_REQUIRED`. For each scored response $i$ with score $s_i \in [S_{\min}, S_{\max}]$:
- Gained contribution above floor: $g_i = \frac{s_i - S_{\min}}{N} \ge 0$, distributed equally across $A_i^+$ (positive themes, fallback all themes, fallback `unthemed_pos`).
- Lost contribution below ceiling: $l_i = -\frac{S_{\max} - s_i}{N} \le 0$, distributed equally across $A_i^-$ (negative themes, fallback all themes, fallback `unthemed_neg`).
- Conservation Invariant: $\sum_{\text{all}} |I^+| + \sum_{\text{all}} |I^-| = \frac{1}{N} \sum_{i=1}^N \big((s_i - S_{\min}) + (S_{\max} - s_i)\big) = S_{\max} - S_{\min} = R$, with $S_{\min} + \sum I^+ = \bar{S}$ and $S_{\max} + \sum I^- = \bar{S}$.
- Secondary tooltip metric: Counterfactual leave-one-out lift $\Delta_t^{\text{LOO}} = \bar{S} - \bar{S}_{\setminus t}$.

#### Period-over-Period Impact Comparison
For every theme $t$, computes $\Delta I_t^+ = I_{t,\text{curr}}^+ - I_{t,\text{prev}}^+$ and $\Delta I_t^- = I_{t,\text{curr}}^- - I_{t,\text{prev}}^-$. Themes with `total_mentions < min_mentions` (default `5`) are grouped under an expandable `"Low-Volume Themes"` tail bucket so low-sample variance never dominates executive rankings while keeping exact 200-point conservation intact!

---

### 2.3 Statistical Anomaly Detection Algorithm (`F-05.5`)

Runs hourly via `detect_anomalies` worker over each Enterprise Space & active Theme on rolling daily/24h buckets:
1. **Minimum Sample Guard (Anti-Noise Filter):** Skip evaluation if observed window sample count $n_t < 15$ OR historical baseline contains `< 14` active days.
2. **Day-of-Week Seasonal Adjustment + EWMA Baseline:**
   - Lookback window: trailing 56 days (8 complete weeks) matching the same day-of-week index $d \in \{0..6\}$ (weekday vs weekend volume/sentiment seasonality).
   - Compute EWMA expected baseline $\hat{\mu}_t$ ($\lambda = 0.25$) over same-weekday observations $\{x_{t-7k}\}_{k=1..8}$ and robust scale via Median Absolute Deviation:
     $$\text{MAD}_t = \text{median}\left(|x_{t-7k} - \tilde{x}_t|\right), \qquad \sigma_{\text{robust}} = \max\left(1.4826 \cdot \text{MAD}_t,\; \sigma_{\text{floor}}\right)$$
     where $\sigma_{\text{floor}} = \sqrt{\max(\hat{\mu}_t, 1)}$ (Poisson variance floor for counts) or `3.0` points for NPS/Net Sentiment.
3. **Modified Z-Score & Directional Trigger:**
   $$Z_t = \frac{x_t - \hat{\mu}_t}{\sigma_{\text{robust}}}$$
   - `theme_volume_spike`: $Z_t \ge +2.5$ AND relative lift $(x_t - \hat{\mu}_t)/\max(\hat{\mu}_t, 1) \ge 0.35$.
   - `theme_negativity_spike`: negative mention count $Z_t \ge +2.5$ AND theme negativity rate rises $\ge +10$ percentage points (Wilson score interval non-overlapping).
   - `metric_drop` (NPS / CSAT / Net Sentiment): $Z_t \le -2.5$ AND absolute drop $\ge 5.0$ points (NPS/NS) or $\ge 4.0\%$ (CSAT).
4. **Severity Mapping:**
   - `low`: $2.5 \le |Z_t| < 3.0$
   - `medium`: $3.0 \le |Z_t| < 4.0$
   - `high`: $4.0 \le |Z_t| < 5.0$
   - `critical`: $|Z_t| \ge 5.0$

---

## 3. Proactive Insights ("Stories") Autonomous Pipeline (`F-06.2`)

Scheduled via `pg_cron` (`0 4 * * 1` weekly for Mon–Sun UTC window; `0 5 1 1,4,7,10 *` quarterly) across every active Space with `proactive_insights_enabled = TRUE`:

### 3.1 Exact Ranking Heuristics for the 4 Story Types
| Story Type | Cadence & Window | Candidate Filter | Deterministic Ranking Score |
| :--- | :--- | :--- | :--- |
| `top_issues` | Weekly (Prior Mon–Sun vs Week-2) | Active Observations where `observation_type = 'issue'` and `period_volume >= 5` | $R = 0.6 \cdot \text{norm}(\text{period\_volume}) + 0.4 \cdot \text{norm}(|I_{\text{theme}}^-|)$ |
| `top_praises` | Weekly (Prior Mon–Sun vs Week-2) | Active Observations where `observation_type = 'praise'` and `period_volume >= 5` | $R = 0.6 \cdot \text{norm}(\text{period\_volume}) + 0.4 \cdot \text{norm}(|I_{\text{theme}}^+|)$ |
| `growing_issues` | Weekly (Prior Mon–Sun vs Week-2) | Active `issue` Observations with `period_volume >= 8` AND `period_volume > prior_volume` | Velocity Score: $G = \left(\frac{V_{\text{curr}} + 3}{V_{\text{prev}} + 3} - 1\right) \cdot \ln(1 + V_{\text{curr}} - V_{\text{prev}})$ (Laplace-smoothed so 1->3 doesn't beat 20->65!) |
| `feature_requests` | Quarterly (Prior Q1–Q4) | Active Observations linked to `is_feature_request_theme = TRUE` OR classified with feature-intent detector (`"wish it had"`, `"please add"`, `"missing feature"`, `"would love"`) | $R = 0.7 \cdot \text{norm}(\text{quarter\_volume}) + 0.3 \cdot \text{norm}(\text{unique\_customers\_or\_arr\_weight})$ |

### 3.2 Maximal Marginal Relevance (MMR) Quote Diversity Selector
For the top 3–7 ranked Observations in a Story, selects 3–8 verbatim snippets from `observation_snippets`:
1. Filter candidate snippets to `removed_at IS NULL`, `length(snippet_text) BETWEEN 35 AND 280` (readable, self-contained quotes).
2. Iteratively select next snippet $s^*$ maximizing:
   $$\text{MMR}(s) = 0.65 \cdot \text{sim}(e_s, c_{\text{obs}}) - 0.35 \cdot \max_{q \in Q_{\text{selected}}} \text{sim}(e_s, e_q)$$
   with hard diversity constraint: at most 1 quote per `author_external_id` and preferring coverage across multiple `data_source_id`s when available.

### 3.3 Grounded Story Synthesis & Publishing Gate
- Passes ONLY structured JSON (top Observations, exact rollup KPIs, chart series arrays, and selected `snippet_id` + `snippet_text` objects) to `ai_model_prompts(prompt_key='story_<type>')`.
- Runs deterministic Grounding Verifier (Section 4.2) ensuring zero fabricated metrics and 100% valid `cited_snippet_ids`, then atomically commits `proactive_stories` + `story_observations` and broadcasts Realtime update.

---

## 4. Lyra Agent — Grounded Conversational RAG & Tool-Use Architecture (`F-06.3`)

```mermaid
flowchart TD
    UserQ["User Question + Space Context + Conversation History"] --> Intent["1. Intent & Scope Classifier"]
    Intent --> Planner["2. Tool-Use Query Planner (LLM)"]
    Planner --> ToolExec["3. Deterministic Tool Execution Layer"]
    ToolExec --> SQLTools["Structured Analytics / Metrics / Impact / Anomalies (PostgreSQL RLS)"]
    ToolExec --> VecTools["Observation & Snippet Retrieval (ChromaDB + PG RLS Intersection)"]
    SQLTools & VecTools --> Synth["4. Grounded Synthesis & Artifact Spec Generator"]
    Synth --> Verifier{"5. Anti-Hallucination & Citation Verifier Gate"}
    Verifier -->|FAIL: Unverified number or quote ID| Retry["Repair Prompt (Max 2 Retries)"]
    Retry --> Synth
    Verifier -->|PASS: 100% Grounded| Stream["6. SSE Stream (Tokens + Interactive Artifacts + Verified Citations)"]
```

### 4.1 Internal Structured Tool Set (Strictly Structured Signals Only)
Lyra Agent NEVER reads raw unindexed table dumps. Its planner invokes 7 typed internal Python tools sharing the exact same service layer as REST `/api/v1` and MCP `/mcp/v1`:
1. `query_metrics(filter_dsl, metrics, compare_mode)` -> Deterministic numbers + deltas + p-values.
2. `query_timeseries(filter_dsl, metric, granularity, group_by)` -> Trend points for chart artifacts.
3. `run_impact_analysis(filter_dsl, target_metric, compare_mode)` -> 200-pt theme decomposition.
4. `search_observations(filter_dsl, query, observation_type, sort_by, limit)` -> Clustered Issues/Praises with volume & WoW velocity.
5. `retrieve_verified_snippets(filter_dsl, observation_id, theme_id, semantic_query, limit)` -> Hybrid ChromaDB + PostgreSQL RLS verified verbatim snippets (`snippet_id`, `feedback_id`, `snippet_text`).
6. `list_recent_anomalies(space_id, severity, date_from)` -> Statistical spikes/drops.
7. `propose_external_action(action_type, payload)` -> Emits `action_confirmation_required` SSE event (NEVER executes Jira/Linear/Slack mutations without explicit user confirmation turn!).

### 4.2 Mandatory Anti-Hallucination & Citation Grounding Protocol
Before finalizing/persisting any `lyra_messages` assistant turn (and buffering citation blocks during SSE streaming):
1. **Metric Number Grounding Check:**
   - Extracts all numeric claims tagged with metric tokens (`[M1]`, NPS/CSAT/Net Sentiment/impact/volume figures) from the draft response.
   - Verifies every cited number matches an exact returned field in `tool_calls` within rounding tolerance ($\le 0.05$ for percentages/scores, exact integer match for counts).
2. **Verbatim Quote Grounding Check:**
   - Every quote citation `[Q1]`, `[Q2]`, ... MUST reference a `snippet_id` present in the current turn's `retrieve_verified_snippets` output.
   - Verifies quoted text is an exact case-normalized substring of `observation_snippets.snippet_text` (Levenshtein edit distance $= 0$ on alphanumeric tokens).
3. **Failure Handling:**
   - If any number or quote fails verification, the Verifier invokes a targeted deterministic repair pass (max 2 retries) listing exact mismatches; if still failing, strips the unverified claim and appends a transparent insufficient-data notice. Zero unverified quotes or fabricated statistics ever persist to `lyra_messages`.
4. **Interactive Artifact Generation (`lyra_artifacts`):**
   - Whenever the response includes a time-series trend, Impact Analysis, or Observation comparison, Lyra emits a validated Pydantic `ArtifactSpec` (`chart_spec` ECharts JSON, `impact_table`, `executive_brief`, or `observation_comparison`) populated directly from deterministic tool outputs (never hand-typed by the LLM!).

---

## 5. LLM & Model Governance (`F-10.5`)

- **Provider-Agnostic `ModelRouter` (Python `httpx`):**
  - Routes logical tasks (`translation`, `absa_fallback`, `observation_namer`, `story_synthesizer`, `lyra_agent_planner`, `lyra_agent_synthesizer`) to configurable Enterprise Zero-Data-Retention (ZDR) endpoints (Anthropic, Google Gemini, OpenAI, or self-hosted vLLM) with circuit-breaker fallback.
- **Per-Tenant Token Budgets & Cost Controls:**
  - Tracks `tokens_input` + `tokens_output` in `usage_quotas.llm_tokens_used` and `lyra_messages`.
  - Free Tier: zero LLM chat budget; local Tier B models handle universal ABSA at near-zero marginal cost.
  - Enterprise Tier: configurable monthly soft/hard LLM token ceiling per org with graceful model tiering (fast model for extraction/translation, reasoning model for Lyra Agent diagnostics).
- **ISO 42001 / EU AI Act Governance Guarantees:**
  - Zero cross-tenant training: tenant feedback and embeddings remain physically segregated; no fine-tuning weights or few-shot caches cross `organization_id` boundaries.
  - Full lineage: every AI output links to `taxonomy_version_id`, `model_identifier`, and `prompt_version_id` (`ai_model_prompts.template_hash`).
  - Human-in-the-Loop Drift Tracking: weekly computation of `taxonomy_versions.override_rate_30d = human_overrides_30d / total_mentions_30d` surfaced in the AI Governance Console (alerting admins if drift exceeds `5%`).
