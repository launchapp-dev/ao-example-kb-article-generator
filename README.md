# KB Article Generator

Turns resolved support tickets into published knowledge base articles — clusters tickets by topic, identifies coverage gaps, drafts articles, reviews quality, publishes, and tracks deflection effectiveness.

## Workflow Diagram

```
[data/imports/*.json]
        │
        ▼
┌──────────────────┐
│  ingest-tickets  │  (command: jq normalize + deduplicate)
│    bash/jq       │
└────────┬─────────┘
         │ data/ticket-store.json
         ▼
┌──────────────────┐
│  cluster-topics  │  (agent: topic-clusterer / sonnet)
│  sequential-     │  Groups tickets by semantic similarity
│  thinking        │  Names clusters, finds patterns
└────────┬─────────┘
         │ data/clusters.json
         ▼
┌──────────────────┐     no-gaps
│  analyze-gaps    │─────────────► [STOP]
│  (haiku)         │
│  gap severity    │  gaps-found
└────────┬─────────┘
         │ data/gap-analysis.json
         ▼
┌──────────────────┐
│  draft-articles  │  (agent: article-drafter / sonnet)
│                  │  Writes Title, Symptoms, Steps,
│                  │  FAQ, Related Articles
└────────┬─────────┘
         │ data/drafts/*.md
         ▼
┌──────────────────┐   revise ──► ┌──────────────────┐
│  review-articles │◄─────────────│  revise-articles  │
│  (sonnet +       │              │  (article-drafter)│
│  seq-thinking)   │──────────────►                   │
└────────┬─────────┘   publish    └──────────────────┘
         │                        (max 3 rework attempts)
         ▼
┌──────────────────┐
│ publish-articles │  (command: copy to kb/articles/,
│   bash           │   update kb/index.json,
│                  │   regenerate kb/README.md)
└──────────────────┘

── Parallel Workflows ──────────────────────────────────────────

Daily:   scan-staleness → evaluate-staleness → (draft → review → publish if stale)
Monthly: compute-deflection → generate-effectiveness-report
```

## Agents

| Agent | Model | Role |
|---|---|---|
| **ticket-aggregator** | claude-haiku-4-5 | Normalizes raw ticket JSON exports, deduplicates, validates |
| **topic-clusterer** | claude-sonnet-4-6 | Groups tickets by semantic similarity, names clusters |
| **gap-analyzer** | claude-haiku-4-5 | Scores KB coverage gaps, evaluates staleness, generates effectiveness reports |
| **article-drafter** | claude-sonnet-4-6 | Writes complete KB articles from ticket clusters |
| **article-reviewer** | claude-sonnet-4-6 | Quality-gates articles with 6-point review checklist |

## Quick Start

```bash
cd examples/kb-article-generator

# Add your ticket exports to the drop zone
cp /path/to/tickets-export.json data/imports/

# Start the daemon and run the pipeline
ao daemon start
ao workflow run generate-articles

# Or let the scheduled workflows handle it automatically
ao daemon start --autonomous
```

The workflow runs weekly automatically (Mondays at 6 AM). Drop JSON files in `data/imports/` anytime — they'll be picked up on the next run.

## Schedules

| Schedule | Cron | Workflow |
|---|---|---|
| Weekly article generation | `0 6 * * 1` | `generate-articles` |
| Daily staleness scan | `0 7 * * *` | `check-staleness` |
| Monthly effectiveness report | `0 8 1 * *` | `effectiveness-report` |

## Directory Layout

```
data/
├── imports/           ← DROP ZONE: put ticket JSON exports here
│   └── sample-tickets.json
├── ticket-store.json  ← Normalized ticket database (grows over time)
├── clusters.json      ← Latest topic clustering output
├── gap-analysis.json  ← Gap scoring and prioritization
├── drafts/            ← Articles awaiting review
├── reviews/           ← Review verdicts per article
├── stale-candidates.json
├── staleness-report.json
├── publish-log.json
└── effectiveness/
    ├── metrics.json
    └── history.json

kb/
├── index.json         ← Article metadata index
├── README.md          ← Auto-generated table of contents
└── articles/          ← Published KB articles

config/
├── kb-config.yaml           ← Thresholds and limits
├── topic-rules.yaml         ← Clustering aliases and rules
└── article-template.yaml    ← Article structure and tone guide

output/
└── effectiveness-report.md  ← Monthly dashboard
```

## Input Format

Drop ticket exports into `data/imports/` as JSON arrays. Each ticket needs at minimum:

```json
{
  "id": "T-1234",
  "subject": "Password reset link expired",
  "body": "Clicked the link but it says expired already.",
  "category": "account-management",
  "resolution": "Cleared cache and resent link. Advised 15-min expiry window.",
  "resolved_at": "2026-03-15T10:30:00Z",
  "tags": ["password", "login"],
  "priority": "medium"
}
```

Tickets without `resolution` are skipped — only resolved tickets feed the KB.

## AO Features Demonstrated

| Feature | Where |
|---|---|
| **Scheduled workflows** | Weekly, daily, monthly cron triggers |
| **Multi-agent pipeline** | 5 specialized agents with different models |
| **Decision routing** | `no-gaps` stops early; `revise` loops back |
| **Rework loops** | Review → revise → review (max 3 attempts) |
| **Command phases** | bash + python3 + jq for data processing |
| **Decision contracts** | `analyze-gaps`, `review-articles`, `evaluate-staleness` |
| **Output contracts** | Structured JSON at every data handoff |
| **Mixed models** | Haiku for fast analysis, Sonnet for reasoning/writing |

## Requirements

- **No API keys needed** — uses only filesystem and sequential-thinking MCP servers
- `jq` installed (for ticket ingestion scripts)
- `python3` installed (for staleness and deflection computation)
- `ao daemon` running
