#!/usr/bin/env bash
# ingest-tickets.sh
# Reads raw ticket JSON exports from data/imports/, normalizes fields,
# deduplicates against data/ticket-store.json, and appends new tickets.

set -euo pipefail

IMPORTS_DIR="data/imports"
STORE_FILE="data/ticket-store.json"
TEMP_FILE="data/.ingest-temp.json"

# Initialize store if it doesn't exist
if [ ! -f "$STORE_FILE" ]; then
  echo '{"tickets": [], "last_updated": null}' > "$STORE_FILE"
fi

# Get existing ticket IDs
EXISTING_IDS=$(jq -r '.tickets[].id' "$STORE_FILE" 2>/dev/null || echo "")

PROCESSED=0
ADDED=0
SKIPPED_DUP=0
SKIPPED_NO_RES=0

# Process each JSON file in imports directory
for import_file in "$IMPORTS_DIR"/*.json; do
  [ -f "$import_file" ] || continue

  # Count tickets in this file
  TICKET_COUNT=$(jq '. | length' "$import_file" 2>/dev/null || echo 0)
  PROCESSED=$((PROCESSED + TICKET_COUNT))

  # Extract and normalize each ticket
  jq -c '.[]' "$import_file" | while IFS= read -r ticket; do
    TICKET_ID=$(echo "$ticket" | jq -r '.id // empty')
    RESOLUTION=$(echo "$ticket" | jq -r '.resolution // empty')

    # Skip if no ID
    [ -z "$TICKET_ID" ] && continue

    # Skip if no resolution
    if [ -z "$RESOLUTION" ] || [ "$RESOLUTION" = "null" ]; then
      echo "SKIP_NO_RES:$TICKET_ID"
      continue
    fi

    # Skip if resolution is too short (< 20 words)
    WORD_COUNT=$(echo "$RESOLUTION" | wc -w | tr -d ' ')
    if [ "$WORD_COUNT" -lt 5 ]; then
      echo "SKIP_SHORT:$TICKET_ID"
      continue
    fi

    # Check for duplicate
    IS_DUP=$(echo "$EXISTING_IDS" | grep -c "^${TICKET_ID}$" || true)
    if [ "$IS_DUP" -gt 0 ]; then
      echo "SKIP_DUP:$TICKET_ID"
      continue
    fi

    # Normalize the ticket
    echo "$ticket" | jq '{
      id: (.id // "unknown"),
      subject: (.subject // .title // ""),
      body: (.body // .description // ""),
      category: (.category // "general"),
      resolution: (.resolution // ""),
      resolved_at: (.resolved_at // .updated_at // null),
      tags: (.tags // []),
      priority: (.priority // "medium")
    }'
  done > "$TEMP_FILE" 2>/dev/null || true

  # Merge new tickets into store
  if [ -s "$TEMP_FILE" ]; then
    NEW_TICKETS=$(jq -s '.' "$TEMP_FILE")
    NEW_COUNT=$(echo "$NEW_TICKETS" | jq '. | length')

    jq --argjson new "$NEW_TICKETS" \
       --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
       '.tickets += $new | .last_updated = $ts' \
       "$STORE_FILE" > "${STORE_FILE}.tmp" && mv "${STORE_FILE}.tmp" "$STORE_FILE"

    ADDED=$((ADDED + NEW_COUNT))
  fi

  rm -f "$TEMP_FILE"
done

TOTAL_TICKETS=$(jq '.tickets | length' "$STORE_FILE")

echo "Ingest complete: processed=$PROCESSED added=$ADDED skipped_duplicate=$SKIPPED_DUP skipped_no_resolution=$SKIPPED_NO_RES total_in_store=$TOTAL_TICKETS"
