#!/usr/bin/env bash
# publish-articles.sh
# For each article with verdict "publish" in data/reviews/, copies the draft
# to kb/articles/, updates kb/index.json, and regenerates kb/README.md.

set -euo pipefail

REVIEWS_DIR="data/reviews"
DRAFTS_DIR="data/drafts"
KB_ARTICLES_DIR="kb/articles"
KB_INDEX="kb/index.json"
PUBLISH_LOG="data/publish-log.json"

mkdir -p "$KB_ARTICLES_DIR"

# Initialize KB index if missing
if [ ! -f "$KB_INDEX" ]; then
  echo '{"articles": [], "last_updated": null}' > "$KB_INDEX"
fi

# Initialize publish log if missing
if [ ! -f "$PUBLISH_LOG" ]; then
  echo '{"publishes": []}' > "$PUBLISH_LOG"
fi

PUBLISHED=0
PUBLISHED_TITLES=""

for review_file in "$REVIEWS_DIR"/*.json; do
  [ -f "$review_file" ] || continue

  VERDICT=$(jq -r '.verdict' "$review_file")
  [ "$VERDICT" = "publish" ] || continue

  CLUSTER_ID=$(jq -r '.cluster_id' "$review_file")
  DRAFT_MD="$DRAFTS_DIR/${CLUSTER_ID}.md"
  DRAFT_JSON="$DRAFTS_DIR/${CLUSTER_ID}.json"

  [ -f "$DRAFT_MD" ] || { echo "Warning: draft not found for $CLUSTER_ID"; continue; }

  # Get article metadata
  TOPIC=$(jq -r '.topic // "unknown"' "$DRAFT_JSON" 2>/dev/null || echo "unknown")
  CATEGORY=$(jq -r '.category // "general"' "$DRAFT_JSON" 2>/dev/null || echo "general")
  TAGS=$(jq -c '.tags // []' "$DRAFT_JSON" 2>/dev/null || echo "[]")
  SOURCE_COUNT=$(jq -r '.source_ticket_count // 0' "$DRAFT_JSON" 2>/dev/null || echo "0")

  # Generate slug from cluster_id
  SLUG=$(echo "$CLUSTER_ID" | tr '[:upper:]' '[:lower:]' | tr ' ' '-')
  DEST_FILE="$KB_ARTICLES_DIR/${SLUG}.md"
  NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)

  # Copy draft to KB
  cp "$DRAFT_MD" "$DEST_FILE"

  # Update KB index
  ARTICLE_ENTRY=$(jq -n \
    --arg id "$CLUSTER_ID" \
    --arg slug "$SLUG" \
    --arg topic "$TOPIC" \
    --arg category "$CATEGORY" \
    --argjson tags "$TAGS" \
    --arg source_count "$SOURCE_COUNT" \
    --arg created_at "$NOW" \
    --arg last_updated "$NOW" \
    '{id: $id, slug: $slug, topic: $topic, category: $category, tags: $tags,
      source_ticket_count: ($source_count | tonumber), created_at: $created_at,
      last_updated: $last_updated}')

  # Remove existing entry for this article (if updating) and add new
  jq --argjson entry "$ARTICLE_ENTRY" \
     --arg ts "$NOW" \
     '.articles = ([.articles[] | select(.id != $entry.id)] + [$entry]) | .last_updated = $ts' \
     "$KB_INDEX" > "${KB_INDEX}.tmp" && mv "${KB_INDEX}.tmp" "$KB_INDEX"

  # Add to publish log
  jq --arg id "$CLUSTER_ID" --arg topic "$TOPIC" --arg ts "$NOW" \
     '.publishes += [{cluster_id: $id, topic: $topic, published_at: $ts}]' \
     "$PUBLISH_LOG" > "${PUBLISH_LOG}.tmp" && mv "${PUBLISH_LOG}.tmp" "$PUBLISH_LOG"

  PUBLISHED=$((PUBLISHED + 1))
  PUBLISHED_TITLES="$PUBLISHED_TITLES\n  - $TOPIC"
done

# Regenerate kb/README.md table of contents
ARTICLE_COUNT=$(jq '.articles | length' "$KB_INDEX")
{
  echo "# Knowledge Base"
  echo ""
  echo "_${ARTICLE_COUNT} articles | Last updated: $(date -u +%Y-%m-%d)_"
  echo ""
  echo "## Articles"
  echo ""
  jq -r '.articles | sort_by(.category, .topic) | .[] |
    "### " + .category + "\n- [" + .topic + "](articles/" + .slug + ".md)"' "$KB_INDEX"
} > kb/README.md

echo "Published $PUBLISHED article(s):$PUBLISHED_TITLES"
echo "KB now contains $ARTICLE_COUNT articles total."
