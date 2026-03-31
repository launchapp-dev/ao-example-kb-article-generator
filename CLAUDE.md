# KB Article Generator — Project Context

This project turns resolved support tickets into published knowledge base articles.

## What This Does

1. **Ingests** raw ticket JSON exports from `data/imports/`
2. **Clusters** tickets by semantic topic similarity
3. **Identifies gaps** where high-volume topics lack KB coverage
4. **Drafts** comprehensive articles from ticket resolution data
5. **Reviews** articles for accuracy, clarity, and completeness
6. **Publishes** approved articles to `kb/articles/`
7. **Tracks** ticket deflection effectiveness monthly

## Key Data Files

| File | Description |
|---|---|
| `data/ticket-store.json` | Normalized, deduplicated ticket database |
| `data/clusters.json` | Latest topic cluster analysis |
| `data/gap-analysis.json` | Ranked coverage gaps with severity scores |
| `data/drafts/{id}.md` | Draft article markdown |
| `data/drafts/{id}.json` | Draft article metadata |
| `data/reviews/{id}.json` | Review verdict and feedback |
| `kb/index.json` | Published article index |
| `kb/articles/{slug}.md` | Published articles |

## Agent Responsibilities

- **ticket-aggregator**: Only parses and normalizes — never writes articles
- **topic-clusterer**: Groups by semantic similarity, uses `config/topic-rules.yaml` for aliases
- **gap-analyzer**: Does three different jobs depending on workflow: gap scoring, staleness evaluation, or effectiveness reporting
- **article-drafter**: Writes from ticket data only — never invents solutions
- **article-reviewer**: Enforces quality gate — must verify solutions against source tickets

## Critical Rules

1. **Never invent resolutions** — every solution in an article must be traceable to a ticket resolution
2. **Verify cross-links** — only link to articles in `kb/index.json` that actually exist
3. **Minimum cluster size** — defined in `config/kb-config.yaml` (default: 5 tickets)
4. **Staleness threshold** — defined in `config/kb-config.yaml` (default: 30 days)
5. **Max articles per run** — defined in `config/kb-config.yaml` (default: 5)

## Article Quality Bar (from article-reviewer)

- Score ≥ 7.5 AND accuracy ≥ 8: publish
- Score 5-7.4 OR accuracy 6-7.9: revise (with specific instructions)
- Score < 5 OR accuracy < 6: reject

## Workflows

- `generate-articles` — full pipeline, runs weekly (Monday 6 AM)
- `check-staleness` — staleness detection, runs daily (7 AM)
- `effectiveness-report` — deflection analysis, runs monthly (1st, 8 AM)
