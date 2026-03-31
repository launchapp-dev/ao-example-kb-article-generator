# KB Article Generator — Build Plan

## Overview

Knowledge base article generation pipeline from support ticket data — ingests resolved
support tickets from JSON exports, clusters them by topic using text similarity analysis,
identifies gaps where high-volume topics lack KB coverage, drafts comprehensive articles
with step-by-step solutions, reviews for quality, publishes to a KB directory, and tracks
deflection effectiveness over time.

All operations use filesystem MCP for data read/write, sequential-thinking MCP for
clustering and analysis reasoning, and command phases with `python3` and `jq` for
data processing. No custom MCP servers needed.

---

## Agents (5)

| Agent | Model | Role |
|---|---|---|
| **ticket-aggregator** | claude-haiku-4-5 | Fast ticket parsing — normalizes raw JSON exports, deduplicates, extracts key fields |
| **topic-clusterer** | claude-sonnet-4-6 | Topic clustering — groups tickets by semantic similarity, names clusters, identifies patterns |
| **gap-analyzer** | claude-haiku-4-5 | Gap detection — compares ticket clusters against existing KB articles, finds uncovered topics |
| **article-drafter** | claude-sonnet-4-6 | Article authoring — writes comprehensive KB articles from ticket clusters with solutions, FAQs, cross-links |
| **article-reviewer** | claude-sonnet-4-6 | Quality review — checks articles for accuracy, completeness, tone, and cross-link integrity |

### MCP Servers Used by Agents

- **filesystem** — all agents read/write JSON data and markdown articles
- **sequential-thinking** — topic-clusterer uses for reasoning through similarity groupings; article-reviewer uses for systematic quality checks

---

## Workflows (3)

### 1. `generate-articles` (primary — scheduled weekly)

Main pipeline: ingest tickets → cluster → find gaps → draft articles → review → publish.

**Phases:**

1. **ingest-tickets** (command)
   - Script: `scripts/ingest-tickets.sh`
   - Reads raw ticket JSON exports from `data/imports/` directory
   - Uses `jq` to normalize fields: id, subject, body, category, resolution, resolved_at, tags
   - Deduplicates by ticket ID against `data/ticket-store.json`
   - Appends new tickets to `data/ticket-store.json`
   - Writes count summary to stdout

2. **cluster-topics** (agent: topic-clusterer)
   - Reads all tickets from `data/ticket-store.json`
   - Uses sequential-thinking to reason through grouping strategy
   - Groups tickets by semantic topic similarity (subject + body + resolution)
   - Names each cluster with a clear, descriptive topic label
   - Identifies recurring patterns and common resolutions within each cluster
   - Extracts recurring questions from ticket subjects
   - Writes clusters to `data/clusters.json`:
     ```json
     {
       "clusters": [
         {
           "id": "cluster-001",
           "topic": "Password Reset Failures",
           "ticket_count": 47,
           "ticket_ids": ["T-1234", "T-1567", ...],
           "common_resolutions": ["Clear browser cache", "Check email spam folder", ...],
           "recurring_questions": ["How do I reset my password?", ...],
           "representative_tickets": [{"id": "T-1234", "subject": "...", "resolution": "..."}],
           "severity_distribution": {"high": 5, "medium": 20, "low": 22}
         }
       ],
       "clustered_at": "ISO8601"
     }
     ```

3. **analyze-gaps** (agent: gap-analyzer)
   - Reads clusters from `data/clusters.json`
   - Reads existing KB article index from `kb/index.json`
   - For each cluster, determines if an existing KB article covers the topic
   - Scores gap severity: ticket_count × recency_weight × (1 if no article exists, 0.5 if article is stale)
   - Ranks uncovered/stale topics by gap severity
   - Writes gap analysis to `data/gap-analysis.json`:
     ```json
     {
       "gaps": [
         {
           "cluster_id": "cluster-001",
           "topic": "Password Reset Failures",
           "ticket_count": 47,
           "gap_type": "missing",
           "gap_severity": 94,
           "existing_article": null,
           "recommendation": "draft-new"
         }
       ],
       "total_gaps": 5,
       "analyzed_at": "ISO8601"
     }
     ```
   - Decision contract: `{verdict: "gaps-found|no-gaps", gap_count, top_topic, reasoning}`

4. **draft-articles** (agent: article-drafter)
   - Reads gap analysis from `data/gap-analysis.json` (top 5 gaps by severity)
   - For each gap, reads the cluster details and representative tickets
   - Drafts a comprehensive KB article in markdown:
     - **Title**: clear, searchable topic name
     - **Summary**: one-paragraph overview of the issue
     - **Symptoms**: what the user experiences (drawn from ticket subjects)
     - **Step-by-Step Solution**: primary resolution path with numbered steps
     - **Alternative Solutions**: other resolutions found in tickets
     - **Common Variations**: edge cases and special scenarios from ticket history
     - **FAQ**: generated from recurring questions in the cluster
     - **Related Articles**: cross-links to other KB articles on related topics
     - **Metadata**: tags, category, created_at, source_ticket_count
   - Writes draft articles to `data/drafts/{cluster-id}.md`
   - Writes draft metadata to `data/drafts/{cluster-id}.json`

5. **review-articles** (agent: article-reviewer)
   - Reads each draft from `data/drafts/`
   - Uses sequential-thinking to systematically evaluate:
     - **Accuracy**: do solutions match what actually resolved tickets?
     - **Completeness**: are all common variations covered?
     - **Clarity**: are steps clear and actionable for end users?
     - **Tone**: professional, helpful, not condescending?
     - **Cross-links**: do referenced articles exist in `kb/index.json`?
     - **Searchability**: will users find this with common search terms?
   - Per article, writes review to `data/reviews/{cluster-id}.json`:
     ```json
     {
       "cluster_id": "cluster-001",
       "verdict": "publish|revise|reject",
       "score": 8.5,
       "issues": [
         {"type": "clarity", "description": "Step 3 is ambiguous — specify which settings menu"}
       ],
       "suggestions": ["Add screenshot placeholder for step 2"],
       "reviewed_at": "ISO8601"
     }
     ```
   - Decision contract: `{verdict: "publish|revise|reject", reasoning, articles_reviewed, publish_count, revise_count}`

6. **publish-articles** (command)
   - Script: `scripts/publish-articles.sh`
   - For each article with verdict "publish" in `data/reviews/`:
     - Copies draft from `data/drafts/{id}.md` to `kb/articles/{slug}.md`
     - Updates `kb/index.json` with new article metadata
     - Generates updated `kb/README.md` table of contents
   - Writes publish summary to `data/publish-log.json`
   - Writes count and titles to stdout

### 2. `check-staleness` (daily — detect stale articles)

**Phases:**

1. **scan-staleness** (command)
   - Script: `scripts/scan-staleness.sh`
   - Compares each KB article's `created_at` / `last_updated` against recent ticket patterns
   - Uses `python3` to compute: if new tickets on a topic have appeared since article was last updated, flag as potentially stale
   - Writes stale candidates to `data/stale-candidates.json`

2. **evaluate-staleness** (agent: gap-analyzer)
   - Reads `data/stale-candidates.json` and corresponding KB articles
   - Reads recent tickets for each flagged topic
   - Determines if the article genuinely needs updating (new solutions, changed procedures, new edge cases)
   - Writes evaluation to `data/staleness-report.json`
   - Decision contract: `{verdict: "updates-needed|current", stale_count, reasoning}`

### 3. `effectiveness-report` (monthly — deflection analysis)

**Phases:**

1. **compute-deflection** (command)
   - Script: `scripts/compute-deflection.sh`
   - For each KB article, counts tickets on matching topics before and after article publication
   - Computes deflection rate: `(tickets_before - tickets_after) / tickets_before`
   - Writes metrics to `data/effectiveness/metrics.json`

2. **generate-report** (agent: gap-analyzer)
   - Reads `data/effectiveness/metrics.json`
   - Produces a formatted effectiveness dashboard at `output/effectiveness-report.md`:
     - Top performing articles (highest deflection)
     - Underperforming articles (low or negative deflection — need rewrite)
     - Overall KB health score
     - Recommendations for next cycle
   - Updates `data/effectiveness/history.json` with monthly snapshot

---

## Decision Contracts

### analyze-gaps verdict
```json
{
  "verdict": "gaps-found | no-gaps",
  "gap_count": 5,
  "top_topic": "Password Reset Failures",
  "reasoning": "47 tickets on password resets with no KB article"
}
```

### review-articles verdict
```json
{
  "verdict": "publish | revise | reject",
  "reasoning": "3 of 5 articles ready to publish, 2 need clarity improvements",
  "articles_reviewed": 5,
  "publish_count": 3,
  "revise_count": 2
}
```

### evaluate-staleness verdict
```json
{
  "verdict": "updates-needed | current",
  "stale_count": 2,
  "reasoning": "2 articles have new resolution patterns not covered"
}
```

---

## Directory Layout

```
config/
├── kb-config.yaml              # KB settings: max articles per run, staleness threshold days
├── topic-rules.yaml            # Clustering hints: known topic aliases, merge rules
└── article-template.yaml       # Article structure template and formatting rules

scripts/
├── ingest-tickets.sh           # Normalize and deduplicate ticket JSON imports
├── publish-articles.sh         # Copy reviewed articles to KB, update index
├── scan-staleness.sh           # Detect stale KB articles based on ticket recency
└── compute-deflection.sh       # Calculate ticket deflection rates per article

data/
├── imports/                    # Drop zone — put raw ticket JSON exports here
│   └── sample-tickets.json     # Sample data for demo
├── ticket-store.json           # Normalized, deduplicated ticket database
├── clusters.json               # Topic clusters from latest analysis
├── gap-analysis.json           # Gap detection results
├── drafts/                     # Draft articles awaiting review
│   ├── {cluster-id}.md         # Article markdown
│   └── {cluster-id}.json       # Article metadata
├── reviews/                    # Review verdicts per article
│   └── {cluster-id}.json       # Review result
├── stale-candidates.json       # Articles flagged for staleness check
├── staleness-report.json       # Staleness evaluation results
├── publish-log.json            # History of published articles
└── effectiveness/
    ├── metrics.json            # Per-article deflection metrics
    └── history.json            # Monthly effectiveness snapshots

kb/
├── index.json                  # Article index: id, slug, topic, tags, dates
├── README.md                   # Auto-generated table of contents
└── articles/                   # Published KB articles
    └── {slug}.md               # Final published article

output/
└── effectiveness-report.md     # Monthly effectiveness dashboard
```

---

## Config Files

### config/kb-config.yaml
```yaml
# How many articles to draft per run (top N gaps by severity)
max_articles_per_run: 5
# Days before an article is considered potentially stale
staleness_threshold_days: 30
# Minimum ticket count for a cluster to be considered for an article
min_cluster_size: 5
# Categories to organize articles
categories:
  - account-management
  - billing
  - technical-issues
  - getting-started
  - integrations
  - security
```

### config/topic-rules.yaml
```yaml
# Known topic aliases — tickets with these terms should cluster together
aliases:
  password-reset: ["forgot password", "can't log in", "reset my password", "locked out"]
  billing-issues: ["charge", "invoice", "payment failed", "refund", "subscription"]
  api-errors: ["401", "403", "rate limit", "API key", "authentication failed"]
# Clusters to always keep separate (never merge)
no_merge:
  - billing-issues
  - security-incidents
```

### config/article-template.yaml
```yaml
structure:
  - section: title
    required: true
  - section: summary
    required: true
    max_words: 100
  - section: symptoms
    required: true
    format: bullet-list
  - section: solution
    required: true
    format: numbered-steps
  - section: alternative-solutions
    required: false
    format: numbered-steps
  - section: common-variations
    required: false
    format: subsections
  - section: faq
    required: true
    min_items: 2
    format: q-and-a
  - section: related-articles
    required: false
    format: link-list
  - section: metadata
    required: true
    fields: [tags, category, source_ticket_count, created_at]
tone: "professional, clear, empathetic — write for a frustrated user seeking help"
reading_level: "8th grade — avoid jargon, explain technical terms"
```

---

## Sample Data

### data/imports/sample-tickets.json
```json
[
  {
    "id": "T-1001",
    "subject": "Can't reset my password",
    "body": "I click the reset link but it says expired. Tried 3 times.",
    "category": "account-management",
    "resolution": "Cleared browser cache and cookies, then the reset link worked. The cached session token was interfering with the reset flow.",
    "resolved_at": "2026-03-15T10:30:00Z",
    "tags": ["password", "login", "cache"],
    "priority": "medium"
  },
  {
    "id": "T-1002",
    "subject": "Payment failed but I was charged",
    "body": "My credit card shows a charge of $49.99 but the app says payment failed and my account is still on free tier.",
    "category": "billing",
    "resolution": "The payment gateway had a timeout. The charge was captured but the webhook failed to update the account. Manually synced the payment status and upgraded the account.",
    "resolved_at": "2026-03-16T14:20:00Z",
    "tags": ["billing", "payment", "webhook"],
    "priority": "high"
  },
  {
    "id": "T-1003",
    "subject": "API returns 401 after rotating keys",
    "body": "I rotated my API keys in the dashboard but now all my requests return 401 Unauthorized. The new key is definitely in my .env file.",
    "category": "technical-issues",
    "resolution": "After key rotation, there is a 60-second propagation delay. Customer was making requests immediately after rotation. Advised waiting 60 seconds. Also confirmed they needed to restart their server to pick up the new .env values.",
    "resolved_at": "2026-03-17T09:00:00Z",
    "tags": ["api", "authentication", "keys"],
    "priority": "medium"
  }
]
```

---

## Schedules

```yaml
schedules:
  - id: weekly-article-gen
    cron: "0 6 * * 1"
    workflow_ref: generate-articles
    enabled: true
  - id: daily-staleness
    cron: "0 7 * * *"
    workflow_ref: check-staleness
    enabled: true
  - id: monthly-effectiveness
    cron: "0 8 1 * *"
    workflow_ref: effectiveness-report
    enabled: true
```

- **Weekly** (Monday 6 AM): Full article generation pipeline
- **Daily** (7 AM): Staleness detection scan
- **Monthly** (1st, 8 AM): Deflection effectiveness report

---

## Key Design Decisions

1. **Haiku for fast ops, Sonnet for reasoning** — ticket-aggregator and gap-analyzer use Haiku
   for speed (structured data processing, comparison). Topic-clusterer, article-drafter, and
   reviewer use Sonnet for semantic understanding and content generation.

2. **File-based ticket store** — tickets accumulate in `data/ticket-store.json` rather than
   needing a database. The `jq`-based ingestion handles dedup. For production scale, this
   could be swapped for a PostgreSQL MCP phase.

3. **Gap severity scoring** — prioritizes article creation by real impact: high ticket volume
   × recency × coverage gap. This ensures the most impactful articles get written first.

4. **Review gate with rework loop** — the review phase can send articles back for revision,
   preventing low-quality content from being published. Max 3 rework attempts before skip.

5. **Deflection tracking** — the effectiveness workflow closes the feedback loop by measuring
   whether articles actually reduce ticket volume. Underperforming articles get flagged for
   rewrite in the next generation cycle.

6. **No custom MCP servers needed** — filesystem for all file I/O, sequential-thinking for
   reasoning, command phases with `jq` and `python3` for data processing. Immediately runnable.
